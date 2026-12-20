import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/shift_page.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

class _ShiftTransport implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://office.test');
  bool requireReason = false;
  bool requireApproval = false;
  bool rejectApproval = false;
  bool noCurrentShift = false;
  bool previousDevice = false;
  bool rejectOpenForPreviousDevice = false;
  bool opened = false;
  bool ambiguousFirstClose = false;
  bool cashNotDelivered = false;
  int closes = 0;
  final requests = <ApiRequest>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.path == M1Routes.shiftCurrent) {
      if (previousDevice) {
        return const ApiResponse(
          200,
          '{"shift":null,"recoveryState":"previous_device"}',
        );
      }
      if (noCurrentShift && !opened) {
        return const ApiResponse(200, '{"shift":null}');
      }
      return const ApiResponse(
        200,
        '{"shift":{"globalId":"shift-1","shiftNumber":12,"status":"open","startTime":"2026-01-01T08:00:00Z","openingBalance":25,"branchId":3,"salesCount":4,"totalSales":140},"serverTime":"2026-01-01T10:00:00Z"}',
      );
    }
    if (request.path == M1Routes.shiftOpen) {
      if (rejectOpenForPreviousDevice) {
        throw ApiError.fromResponse(409, '{"error":"shift_already_open"}');
      }
      opened = true;
      return ApiResponse(
        201,
        jsonEncode({
          'shiftGlobalId': 'shift-new',
          'status': 'open',
          'openingBalance': (request.body as Map)['openingBalance'],
          'shiftNumber': 13,
        }),
      );
    }
    if (request.path == M1Routes.shiftLookup) {
      return const ApiResponse(
        200,
        '{"shift":{"globalId":"shift-1","status":"needs_reconciliation"},"operation":{"outcome":"needs_reconciliation"}}',
      );
    }
    if (request.path == '/api/approvals/grant') {
      if (rejectApproval) {
        throw ApiError.fromResponse(
          403,
          '{"code":"self_approval","error":"self_approval"}',
        );
      }
      return const ApiResponse(200, '{"proof":"manager-proof"}');
    }
    if (request.path == M1Routes.shiftClose) {
      closes++;
      if (ambiguousFirstClose && closes == 1) {
        throw ApiError.network(StateError('lost close response'));
      }
      final body = request.body as Map;
      if (requireReason && (body['reason'] == null || body['reason'] == '')) {
        throw ApiError.fromResponse(
          422,
          '{"error":"variance_reason_required"}',
        );
      }
      if (requireApproval && body['approvalProof'] == null) {
        throw ApiError.fromResponse(
          422,
          '{"error":"variance_approval_required","criticalLimit":100,"variance":300}',
        );
      }
      if (cashNotDelivered) {
        return const ApiResponse(200,
            '{"operationId":"op-1","shiftGlobalId":"shift-1","status":"closed","cashNotDeliveredAmount":115,"cashNotDeliveredReason":"missing central safe"}');
      }
      return const ApiResponse(
        200,
        '{"operationId":"op-1","shiftGlobalId":"shift-1","status":"closed","expectedCash":120,"actualCash":115,"variance":-5,"closingSnapshot":{"v":1,"invoiceCount":4,"totalSales":140,"systemCash":120,"actualCash":115,"cashVariance":-5,"totalSales":140}}',
      );
    }
    return const ApiResponse(404, '{"error":"not_found"}');
  }
}

M1PosApiClient _api(_ShiftTransport transport) => M1PosApiClient(
  transport: transport,
  headers: const ApiHeaderBuilder(appVersion: 'test'),
  credentials: const ApiCredentials(
    deviceId: 'device-1',
    deviceToken: 'token',
    sessionToken: 'session',
  ),
);

Future<void> _show(
  WidgetTester tester,
  _ShiftTransport transport, {
  PosHoldsStore? store,
}) async {
  await tester.pumpWidget(
    PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 'Test',
      home: Scaffold(
        body: ShiftPage(
          apiOverride: _api(transport),
          localStoreOverride: store ?? PosHoldsStore.memory(),
          ownerUserId: 5,
          branchId: 3,
          deviceId: 'device-1',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets(
    'DEFECT-086 previous device directs cashier to desktop without opening',
    (tester) async {
      final transport = _ShiftTransport()..previousDevice = true;
      await _show(tester, transport);
      expect(
        find.text(
          'Ask the branch manager to close the previous device’s shift from the desktop.',
        ),
        findsOneWidget,
      );
      expect(find.text('Open shift'), findsNothing);
      expect(
        find.text('No open shift. Open a shift before selling.'),
        findsNothing,
      );
      expect(
        transport.requests.where((r) => r.path == M1Routes.shiftOpen),
        isEmpty,
      );
      transport.previousDevice = false;
      transport.noCurrentShift = true;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      expect(find.text('Open shift'), findsOneWidget);
    },
  );

  testWidgets(
    'DEFECT-086 stale open conflict can open with a new key after desktop closure',
    (tester) async {
      final transport = _ShiftTransport()
        ..noCurrentShift = true
        ..rejectOpenForPreviousDevice = true;
      await _show(tester, transport);
      await tester.enterText(find.byType(TextField).first, '5');
      await tester.tap(find.text('Open shift'));
      await tester.pumpAndSettle();
      expect(find.text('Open shift'), findsNothing);
      transport.rejectOpenForPreviousDevice = false;
      await tester.tap(find.byIcon(Icons.refresh));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '5');
      await tester.tap(find.text('Open shift'));
      await tester.pumpAndSettle();
      final opens = transport.requests
          .where((r) => r.path == M1Routes.shiftOpen)
          .toList();
      expect(opens, hasLength(2));
      expect(
        opens.last.headers['x-idempotency-key'],
        isNot(opens.first.headers['x-idempotency-key']),
      );
      expect(
        (opens.last.body as Map)['globalId'],
        isNot((opens.first.body as Map)['globalId']),
      );
    },
  );

  testWidgets(
    'no current shift opens with opening cash and stable idempotency request',
    (tester) async {
      final transport = _ShiftTransport()..noCurrentShift = true;
      await _show(tester, transport);
      expect(
        find.text('No open shift. Open a shift before selling.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).first, '32.5');
      await tester.tap(find.text('Open shift'));
      await tester.pumpAndSettle();
      final request = transport.requests.lastWhere(
        (r) => r.path == M1Routes.shiftOpen,
      );
      expect((request.body as Map)['openingBalance'], 32.5);
      expect(request.headers['x-idempotency-key'], isNotEmpty);
      expect(find.text('Shift number: #13'), findsOneWidget);
    },
  );

  testWidgets('opening cash starts empty and typing 10 sends exactly 10.0', (
    tester,
  ) async {
    final transport = _ShiftTransport()..noCurrentShift = true;
    await _show(tester, transport);
    final openingField = tester.widget<TextField>(find.byType(TextField).first);
    expect(openingField.controller!.text, isEmpty);
    expect(openingField.decoration!.hintText, '0.00');
    await tester.enterText(find.byType(TextField).first, '10');
    await tester.tap(find.text('Open shift'));
    await tester.pumpAndSettle();
    final request = transport.requests.lastWhere(
      (r) => r.path == M1Routes.shiftOpen,
    );
    expect((request.body as Map)['openingBalance'], 10.0);
  });

  testWidgets(
    'open, current shift details, blind close, required reason, and server receipt',
    (tester) async {
      final transport = _ShiftTransport()..requireReason = true;
      await _show(tester, transport);
      expect(find.text('Shift number: #12'), findsOneWidget);
      expect(find.text('Sales count: 4'), findsOneWidget);
      expect(find.text('Sales total: 140.00'), findsOneWidget);
      await tester.tap(find.text('Close shift'));
      await tester.pumpAndSettle();
      expect(find.textContaining('expected cash stays hidden'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '115');
      await tester.tap(find.text('Submit count and close'));
      await tester.pumpAndSettle();
      expect(transport.closes, 1);
      expect(find.textContaining('A reason is required'), findsWidgets);
      await tester.enterText(find.byType(TextField).at(2), 'drawer recount');
      await tester.tap(find.text('Submit count and close'));
      await tester.pumpAndSettle();
      expect(find.text('Shift closing receipt'), findsOneWidget);
      expect(find.text('Expected cash: 120.00'), findsOneWidget);
      final closeRequest = transport.requests.lastWhere(
        (r) => r.path == M1Routes.shiftClose,
      );
      expect(closeRequest.headers['x-idempotency-key'], isNotEmpty);
      expect((closeRequest.body as Map)['actualCash'], 115);
      expect((closeRequest.body as Map).containsKey('expectedCash'), isFalse);
      expect((closeRequest.body as Map)['reason'], 'drawer recount');
    },
  );

  testWidgets('ALERT-371 warns when the server could not deliver cash', (tester) async {
    final transport = _ShiftTransport()..cashNotDelivered = true;
    await _show(tester, transport);
    await tester.tap(find.text('Close shift'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '115');
    await tester.tap(find.text('Submit count and close'));
    await tester.pumpAndSettle();
    expect(find.textContaining('(115.00) was not delivered'), findsOneWidget);
  });

  testWidgets(
    'reason precedes approval and approved retry preserves count with a new key',
    (tester) async {
      final transport = _ShiftTransport()
        ..requireReason = true
        ..requireApproval = true;
      await _show(tester, transport);
      await tester.tap(find.text('Close shift'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '700');
      await tester.tap(find.text('Submit count and close'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.enterText(find.byType(TextField).at(2), 'drawer recount');
      await tester.tap(find.text('Submit count and close'));
      await tester.pumpAndSettle();
      expect(find.text('Manager approval for shift variance'), findsOneWidget);
      final dialog = find.byType(AlertDialog);
      final fields = find.descendant(
        of: dialog,
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(0), 'manager');
      await tester.enterText(fields.at(1), 'secret');
      await tester.tap(find.text('Approve variance'));
      await tester.pumpAndSettle();
      expect(find.text('Shift closing receipt'), findsOneWidget);
      final closes = transport.requests
          .where((r) => r.path == M1Routes.shiftClose)
          .toList();
      expect(closes, hasLength(3));
      expect(
        closes.map((r) => r.headers['x-idempotency-key']).toSet(),
        hasLength(3),
      );
      expect((closes.last.body as Map)['actualCash'], 700);
      expect((closes.last.body as Map)['reason'], 'drawer recount');
      expect((closes.last.body as Map)['approvalProof'], 'manager-proof');
      final grant = transport.requests.singleWhere(
        (r) => r.path == '/api/approvals/grant',
      );
      expect((grant.body as Map)['scope'], 'shift_variance');
      expect((grant.body as Map)['permission'], 'approve_high_value_return');
    },
  );

  testWidgets('refused manager can cancel without losing the blind count', (
    tester,
  ) async {
    final transport = _ShiftTransport()
      ..requireApproval = true
      ..rejectApproval = true;
    await _show(tester, transport);
    await tester.tap(find.text('Close shift'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '700');
    await tester.tap(find.text('Submit count and close'));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(fields.at(2), 'manager-card');
    await tester.tap(find.text('Approve variance'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Approval failed.'), findsOneWidget);
    expect(transport.closes, 1);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      '700',
    );
    expect(find.text('Shift closing receipt'), findsNothing);
  });

  testWidgets(
    'restored approved close retains proof and original operation key',
    (tester) async {
      final store = PosHoldsStore.memory();
      await store.saveShiftCloseIntent(
        deviceId: 'device-1',
        ownerUserId: 5,
        branchId: 3,
        shiftGlobalId: 'shift-1',
        idempotencyKey: 'approved-before-restart',
        actualCash: 700,
        reason: 'recount',
        notes: 'keep note',
        approvalProof: 'original-proof',
      );
      final transport = _ShiftTransport()..requireApproval = true;
      await _show(tester, transport, store: store);
      expect(
        double.parse(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
        ),
        700,
      );
      await tester.tap(find.text('Check, then retry the same operation'));
      await tester.pumpAndSettle();
      expect(find.text('Shift closing receipt'), findsOneWidget);
      final close = transport.requests.singleWhere(
        (r) => r.path == M1Routes.shiftClose,
      );
      expect(close.headers['x-idempotency-key'], 'approved-before-restart');
      expect((close.body as Map)['approvalProof'], 'original-proof');
      expect((close.body as Map)['actualCash'], 700);
      expect((close.body as Map)['reason'], 'recount');
      expect((close.body as Map)['notes'], 'keep note');
      expect(
        transport.requests.where((r) => r.path == '/api/approvals/grant'),
        isEmpty,
      );
    },
  );

  testWidgets(
    'ambiguous close performs lookup and retry keeps its idempotency key',
    (tester) async {
      final transport = _ShiftTransport()..ambiguousFirstClose = true;
      await _show(tester, transport);
      await tester.tap(find.text('Close shift'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '115');
      await tester.tap(find.text('Submit count and close'));
      await tester.pumpAndSettle();
      expect(find.textContaining('needs reconciliation'), findsWidgets);
      expect(
        transport.requests.any((r) => r.path == M1Routes.shiftLookup),
        isTrue,
      );
      await tester.tap(find.text('Check, then retry the same operation'));
      await tester.pumpAndSettle();
      final keys = transport.requests
          .where((r) => r.path == M1Routes.shiftClose)
          .map((r) => r.headers['x-idempotency-key'])
          .toList();
      expect(keys, hasLength(2));
      expect(keys[0], keys[1]);
      expect(find.text('Shift closing receipt'), findsOneWidget);
    },
  );

  testWidgets(
    'close is blocked while this device has pending sales for the shift',
    (tester) async {
      final store = PosHoldsStore.memory();
      await store.queueSale(
        globalId: 'sale-1',
        idempotencyKey: 'sale-key',
        deviceId: 'device-1',
        ownerUserId: 5,
        branchId: 3,
        shiftGlobalId: 'shift-1',
        sale: {'globalId': 'sale-1'},
      );
      final transport = _ShiftTransport();
      await _show(tester, transport, store: store);
      expect(find.text('This device’s pending sales: 1'), findsOneWidget);
      await tester.tap(find.text('Close shift'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '115');
      await tester.tap(find.text('Submit count and close'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Close is blocked'), findsOneWidget);
      expect(transport.closes, 0);
    },
  );

  testWidgets(
    'cached shift is visible read-only while the office is unreachable',
    (tester) async {
      final store = PosHoldsStore.memory();
      final cached = M1PosShift.fromJson({
        'globalId': 'shift-cached',
        'status': 'open',
        'openingBalance': 5,
        'branchId': 3,
      });
      await store.saveShiftSnapshot(
        deviceId: 'device-1',
        ownerUserId: 5,
        branchId: 3,
        shift: cached,
      );
      final offline = _ShiftTransport();
      // Current route is converted to a network failure by wrapping the transport.
      final unavailable = _OfflineTransport(offline);
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('en')),
          title: (_) => 'Test',
          home: Scaffold(
            body: ShiftPage(
              apiOverride: M1PosApiClient(
                transport: unavailable,
                headers: const ApiHeaderBuilder(appVersion: 'test'),
                credentials: const ApiCredentials(
                  deviceId: 'device-1',
                  deviceToken: 'token',
                  sessionToken: 'session',
                ),
              ),
              localStoreOverride: store,
              ownerUserId: 5,
              branchId: 3,
              deviceId: 'device-1',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('cached shift data is read-only'),
        findsOneWidget,
      );
      expect(find.text('Shift number: #—'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Close shift'),
            )
            .onPressed,
        isNull,
      );
    },
  );
}

class _OfflineTransport implements ApiTransport {
  _OfflineTransport(this.inner);
  final _ShiftTransport inner;
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => inner.baseUri;
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.path == M1Routes.shiftCurrent) {
      throw ApiError.network(StateError('offline'));
    }
    return inner.send(request);
  }
}
