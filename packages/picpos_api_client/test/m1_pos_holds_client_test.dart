import 'dart:convert';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeTransport transport;
  late M1PosApiClient api;
  setUp(() {
    transport = FakeTransport(
      TransportKind.lan,
      handler: (r) {
        if (r.method == 'GET')
          return const ApiResponse(200, '{"holds":[{"global_id":"h1"}]}');
        if (r.path == M1Routes.holdLock('h1'))
          return const ApiResponse(200, '{"lockToken":"lock","version":1}');
        if (r.path == M1Routes.holdCancel('h1'))
          return const ApiResponse(200, '{"status":"cancelled"}');
        if (r.path == M1Routes.holdRestore('h1') &&
            (r.body as Map)['preview'] == true)
          return const ApiResponse(
            200,
            '{"preview":true,"differences":[{"productId":3,"oldPrice":4,"newPrice":5}]}',
          );
        if (r.path == M1Routes.holdRestore('h1'))
          return const ApiResponse(
            201,
            '{"global_id":"h2","origin_hold_id":1}',
          );
        if (r.method == 'PUT' && (r.body as Map)['preview'] == true)
          return const ApiResponse(
            200,
            '{"preview":true,"differences":[{"productId":3,"oldPrice":4,"newPrice":5}]}',
          );
        if (r.method == 'PUT')
          return const ApiResponse(409, '{"error":"stale_version"}');
        return const ApiResponse(201, '{"global_id":"h1","version":1}');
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

  test(
    'hold list/create/lock/update/cancel/restore use authenticated M1 contract',
    () async {
      expect((await api.listHolds()).single['global_id'], 'h1');
      final created = await api.createHold({
        'globalId': 'stable-id',
        'items': [],
      });
      expect(created['global_id'], 'h1');
      expect((await api.lockHold('h1'))['lockToken'], 'lock');
      expect(
        ((await api.previewHoldUpdate('h1', {
                  'version': 1,
                  'lockToken': 'lock',
                }))['differences']
                as List)
            .single['newPrice'],
        5,
      );
      expect(
        ((await api.previewHoldRestore('h1', 'stable-new-id'))['differences']
                as List)
            .single['oldPrice'],
        4,
      );
      await api.previewHoldRestore(
        'h1',
        'stable-new-id',
        keepOldPrice: true,
        priceReason: 'approved exception',
      );
      final restorePreview = transport.requests.lastWhere(
        (request) =>
            request.path == M1Routes.holdRestore('h1') &&
            (request.body as Map)['preview'] == true,
      );
      expect((restorePreview.body as Map)['keepOldPrice'], true);
      expect((restorePreview.body as Map)['priceReason'], 'approved exception');
      await expectLater(
        api.updateHold('h1', {'version': 0}),
        throwsA(
          isA<M1PosApiError>().having((e) => e.code, 'code', 'stale_version'),
        ),
      );
      expect(
        (await api.cancelHold(
          'h1',
          version: 1,
          reason: 'customer request',
        ))['status'],
        'cancelled',
      );
      expect(
        (await api.restoreHold('h1', {
          'globalId': 'new-id',
          'acceptRepricing': true,
        }))['origin_hold_id'],
        1,
      );
      expect(
        transport.requests.every((r) => r.headers['x-session-token'] == 's'),
        isTrue,
      );
      expect(
        jsonDecode(jsonEncode((transport.requests[1].body as Map)))['globalId'],
        'stable-id',
      );
    },
  );
}
