import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeTransport transport;
  late M1PosApiClient api;
  setUp(() {
    transport = FakeTransport(
      TransportKind.lan,
      handler: (request) {
        if (request.path == '/api/approvals/grant') {
          return const ApiResponse(200, '{"proof":"signed-proof"}');
        }
        if (request.path == M1Routes.shiftCurrent) {
          return const ApiResponse(
            200,
            '{"shift":{"globalId":"shift-1","status":"open","startTime":"2026-01-01T08:00:00Z","openingBalance":20,"branchId":3,"shiftNumber":7,"salesCount":2,"totalSales":50},"serverTime":"2026-01-01T09:00:00Z"}',
          );
        }
        if (request.path == M1Routes.shiftLookup) {
          return const ApiResponse(
            200,
            '{"shift":{"globalId":"shift-1","status":"closed","expectedCash":70,"actualCash":65,"variance":-5,"closingSnapshot":{"v":1,"actualCash":65}}}',
          );
        }
        if (request.path == M1Routes.shiftOpen) {
          return const ApiResponse(
            201,
            '{"shiftGlobalId":"shift-1","status":"open","openingBalance":20}',
          );
        }
        if (request.path == M1Routes.shiftClose) {
          final body = request.body as Map;
          if ((body['reason'] as String? ?? '').isEmpty) {
            return const ApiResponse(
              422,
              '{"error":"variance_reason_required"}',
            );
          }
          if (body['reason'] == 'critical' && body['approvalProof'] == null) {
            return const ApiResponse(
              422,
              '{"error":"variance_approval_required","criticalLimit":100,"variance":300}',
            );
          }
          return const ApiResponse(
            200,
            '{"operationId":"op-1","shiftGlobalId":"shift-1","status":"closed","expectedCash":70,"actualCash":65,"variance":-5,"closingSnapshot":{"v":1,"actualCash":65}}',
          );
        }
        return const ApiResponse(404, '{"error":"not_found"}');
      },
    );
    api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'd',
        deviceToken: 't',
        sessionToken: 's',
      ),
    );
  });

  test('current and open use typed fields and idempotency header', () async {
    final current = await api.currentShift();
    expect(current.shift!.globalId, 'shift-1');
    expect(current.shift!.salesCount, 2);
    expect(current.shift!.shiftNumber, 7);
    final opened = await api.openShift(
      globalId: 'shift-1',
      openingBalance: 20,
      idempotencyKey: 'open-key',
    );
    expect(opened.shift.status, 'open');
    final request = transport.requests.last;
    expect(request.headers['x-idempotency-key'], 'open-key');
    expect(request.body, {'globalId': 'shift-1', 'openingBalance': 20});
  });

  test(
    'blind close carries only counted cash and optional reason/notes',
    () async {
      await api.closeShift(
        shiftGlobalId: 'shift-1',
        actualCash: 65,
        idempotencyKey: 'close-key',
        reason: 'recount',
        notes: 'drawer',
      );
      final request = transport.requests.last;
      expect(request.headers['x-idempotency-key'], 'close-key');
      expect(request.body, {
        'shiftGlobalId': 'shift-1',
        'actualCash': 65,
        'reason': 'recount',
        'notes': 'drawer',
        'closingMethod': 'normal',
      });
      expect((await api.lookupShift('shift-1')).shift.status, 'closed');
      expect(transport.requests.last.query, {'shiftGlobalId': 'shift-1'});
    },
  );

  test('server variance reason requirement stays a typed API error', () async {
    await expectLater(
      api.closeShift(
        shiftGlobalId: 'shift-1',
        actualCash: 65,
        idempotencyKey: 'close-key',
      ),
      throwsA(
        isA<M1PosApiError>().having(
          (error) => error.code,
          'code',
          'variance_reason_required',
        ),
      ),
    );
  });

  test(
    'critical close exposes approval error and carries manager proof on new attempt',
    () async {
      await expectLater(
        api.closeShift(
          shiftGlobalId: 'shift-1',
          actualCash: 65,
          idempotencyKey: 'before-proof',
          reason: 'critical',
        ),
        throwsA(
          isA<M1PosApiError>().having(
            (e) => e.code,
            'code',
            'variance_approval_required',
          ),
        ),
      );
      final proof = await api.grantShiftVarianceApproval(
        username: 'manager',
        password: 'pin',
      );
      expect(proof, 'signed-proof');
      expect(transport.requests.last.body, {
        'permission': 'approve_high_value_return',
        'scope': 'shift_variance',
        'username': 'manager',
        'password': 'pin',
      });
      final closed = await api.closeShift(
        shiftGlobalId: 'shift-1',
        actualCash: 65,
        idempotencyKey: 'with-proof',
        reason: 'critical',
        approvalProof: proof,
      );
      expect(closed.shift.status, 'closed');
      expect((transport.requests.last.body as Map)['approvalProof'], proof);
      expect(
        transport.requests.last.headers['x-idempotency-key'],
        'with-proof',
      );
    },
  );

  test('ambiguous close can lookup and retry with the identical key', () async {
    final close = transport;
    var first = true;
    final ambiguous = FakeTransport(
      TransportKind.lan,
      handler: (request) {
        if (request.path == M1Routes.shiftClose && first) {
          first = false;
          throw ApiError.network(StateError('response lost'));
        }
        if (request.path == M1Routes.shiftLookup) {
          return const ApiResponse(
            200,
            '{"shift":{"globalId":"shift-1","status":"needs_reconciliation"}}',
          );
        }
        return const ApiResponse(
          200,
          '{"shiftGlobalId":"shift-1","status":"closed","closingSnapshot":{"v":1}}',
        );
      },
    );
    final retryApi = M1PosApiClient(
      transport: ambiguous,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'd',
        deviceToken: 't',
        sessionToken: 's',
      ),
    );
    await expectLater(
      retryApi.closeShift(
        shiftGlobalId: 'shift-1',
        actualCash: 65,
        idempotencyKey: 'same-key',
      ),
      throwsA(
        isA<M1PosApiError>().having(
          (error) => error.kind,
          'kind',
          ApiErrorKind.network,
        ),
      ),
    );
    await retryApi.lookupShift('shift-1');
    await retryApi.closeShift(
      shiftGlobalId: 'shift-1',
      actualCash: 65,
      idempotencyKey: 'same-key',
    );
    expect(
      ambiguous.requests
          .where((request) => request.path == M1Routes.shiftClose)
          .map((request) => request.headers['x-idempotency-key']),
      ['same-key', 'same-key'],
    );
    expect(close.requests, isEmpty);
  });
}
