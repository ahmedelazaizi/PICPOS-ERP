import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/screens/holds_page.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

class _HoldTransport implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://holds.test');
  bool failHold = true;
  bool offline = false;
  bool includeCashSafe = true;
  String holdStatus = 'active';
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest r) async {
    requests.add(r);
    if (offline && r.method == 'GET') throw ApiError.network('offline');
    if (r.method == 'GET' && r.path == M1Routes.holds) {
      return ApiResponse(
        200,
        jsonEncode({
          'holds': [
            {
              'global_id': 'saved-hold-1',
              'status': holdStatus,
              'owner_user_id': 5,
              'created_at': 1,
              'version': 1,
              'payload_json': jsonEncode({
                'discount': 0,
                'items': [
                  {'productId': 11, 'quantity': 1, 'unitPrice': 2},
                ],
              }),
            },
          ],
        }),
      );
    }
    if (r.method == 'GET') {
      return ApiResponse(
        200,
        jsonEncode({
          'branch': {'id': 3},
          'warehouse': {'id': 4},
          'user': {'id': 5},
          'paymentMethods': ['cash'],
          'safes': includeCashSafe ? [{'id': 9, 'safeType': 'cash'}] : [],
          'policy': {'canEditPrice': true, 'canManageHolds': true},
          'catalog': [
            {'id': 11, 'name': 'Tea', 'code': 'T', 'salePrice': 10, 'taxRate': 0},
          ],
        }),
      );
    }
    if (r.path == M1Routes.holdRestore('saved-hold-1') &&
        (r.body as Map)['preview'] == true) {
      return const ApiResponse(
        200,
        '{"preview":true,"differences":[{"productId":11,"oldPrice":2,"newPrice":10,"oldTaxRate":0,"newTaxRate":0,"oldStock":5,"newStock":4}]}',
      );
    }
    if (r.path == M1Routes.hold('saved-hold-1') &&
        (r.body as Map)['preview'] == true) {
      return const ApiResponse(
        200,
        '{"preview":true,"differences":[{"productId":11,"oldPrice":2,"newPrice":10,"oldTaxRate":0,"newTaxRate":0,"oldStock":5,"newStock":4,"oldDiscount":1,"newDiscount":2,"unavailable":false}]}',
      );
    }
    if (r.path == M1Routes.holdLock('saved-hold-1')) {
      return const ApiResponse(200, '{"lockToken":"edit-lock","version":1}');
    }
    if (r.path == M1Routes.holdRestore('saved-hold-1')) {
      return const ApiResponse(
        201,
        '{"global_id":"restored-hold-2","status":"active"}',
      );
    }
    if (r.path == M1Routes.holds) {
      if (failHold) {
        throw ApiError.network('offline');
      }
      return ApiResponse(
        201,
        jsonEncode({
          'global_id': (r.body as Map)['globalId'],
          'status': 'active',
        }),
      );
    }
    if ((r.body as Map)['dryRun'] == true) {
      return const ApiResponse(
        200,
        '{"total":10,"items":[{"productId":11,"quantity":1,"unitPrice":10}]}',
      );
    }
    return const ApiResponse(200, '{}');
  }
}

void main() {
  setUpAll(loadTestFonts);

  test('pending retries are scoped to the saved owner and branch', () async {
    final store = PosHoldsStore.memory();
    await store.savePending('mine', {'globalId': 'mine'}, ownerUserId: 5, branchId: 3);
    await store.savePending('other-user', {'globalId': 'other-user'}, ownerUserId: 6, branchId: 3);
    await store.savePending('other-branch', {'globalId': 'other-branch'}, ownerUserId: 5, branchId: 4);
    final restartedStore = PosHoldsStore(store.store);
    final transport = _HoldTransport()..failHold = false;
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );

    expect(await restartedStore.allFor(5, 3), hasLength(1));
    expect(await restartedStore.syncPending(api, ownerUserId: 5, branchId: 3), 1);
    final sends = transport.requests.where((r) => r.method == 'POST' && r.path == M1Routes.holds);
    expect(sends.map((r) => (r.body as Map)['globalId']), ['mine']);
    expect((await restartedStore.allFor(6, 3)).single['synced'], false);
    expect((await restartedStore.allFor(5, 4)).single['synced'], false);
  });

  test('wipe clears persisted hold drafts after a session restart', () async {
    final store = PosHoldsStore.memory();
    final secrets = MemorySecretStore();
    Future<PosHoldsStore> openStore(SecretStore _) async =>
        PosHoldsStore(store.store);
    final firstSession = PosSession(
      secrets,
      holdsStoreFactory: openStore,
    );
    await (await firstSession.holdsStore).savePending(
      'persisted-before-restart',
      {'globalId': 'persisted-before-restart'},
      ownerUserId: 5,
      branchId: 3,
    );
    await firstSession.signOut();
    expect(await PosHoldsStore(store.store).allFor(5, 3), hasLength(1));

    final restartedSession = PosSession(
      secrets,
      holdsStoreFactory: openStore,
    );
    await restartedSession.wipe();

    expect(await PosHoldsStore(store.store).allFor(5, 3), isEmpty);
  });

  testWidgets('offline holds screen restores only its cached owner drafts', (tester) async {
    final store = PosHoldsStore.memory();
    await store.savePending(
      'offline-owned-draft',
      {
        'globalId': 'offline-owned-draft',
        'items': [
          {'productId': 11, 'quantity': 2, 'unitPrice': 10, 'discount': 0},
        ],
      },
      ownerUserId: 5,
      branchId: 3,
    );
    await store.savePending(
      'hidden-other-cashier',
      {'globalId': 'hidden-other-cashier', 'items': []},
      ownerUserId: 6,
      branchId: 3,
    );
    final secrets = MemorySecretStore();
    final identityWriter = PosSession(secrets)..branchId = 3;
    await identityWriter.rememberHoldOwner(5, 3);
    secrets.values.addAll({
      'pos.url': 'https://holds.test',
      'pos.fingerprint': 'fingerprint',
      'pos.deviceId': 'device',
      'pos.deviceToken': 'device-token',
      'pos.branchId': '3',
      'pos.sessionToken': 'session-token',
      'pos.username': 'cashier',
    });
    final transport = _HoldTransport()..offline = true;
    final session = PosSession(
      secrets,
      clientFactory: (uri, fingerprint, credentials) => DeviceLanClient(
        transport: transport,
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        kind: PosSession.kind,
        credentials: credentials,
      ),
    );
    await session.restore();
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'test',
        home: Scaffold(body: HoldsPage(session: session, storeOverride: PosHoldsStore(store.store))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('offline-owned-draft'), findsOneWidget);
    expect(find.textContaining('11 × 2 @ 10'), findsOneWidget);
    expect(find.textContaining('hidden-other-cashier'), findsNothing);
    expect(find.textContaining('Pending — not synced'), findsOneWidget);
  });

  testWidgets(
    'basket hold stays local pending until server acknowledges same globalId',
    (tester) async {
      final transport = _HoldTransport();
      final api = M1PosApiClient(
        transport: transport,
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(
          deviceId: 'd',
          deviceToken: 't',
          sessionToken: 's',
        ),
      );
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('en')),
          title: (_) => 'test',
          home: Scaffold(body: SalePage(apiOverride: api)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.add_shopping_cart));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hold order'));
      await tester.pumpAndSettle();
      expect(find.text('Pending — not synced'), findsNWidgets(2));
      final first = transport.requests
          .where((r) => r.path == M1Routes.holds)
          .single;
      final gid = (first.body as Map)['globalId'];
      transport.failHold = false;
      await tester.tap(find.text('Hold order'));
      await tester.pumpAndSettle();
      expect(find.text('Hold saved on server'), findsOneWidget);
      final attempts = transport.requests
          .where((r) => r.path == M1Routes.holds)
          .toList();
      expect(attempts, hasLength(2));
      expect((attempts.last.body as Map)['globalId'], gid);
    },
  );

  testWidgets('hold remains available when no cash safe is configured', (
    tester,
  ) async {
    final transport = _HoldTransport()
      ..failHold = false
      ..includeCashSafe = false;
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'd',
        deviceToken: 't',
        sessionToken: 's',
      ),
    );
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'test',
        home: Scaffold(body: SalePage(apiOverride: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_shopping_cart));
    await tester.pumpAndSettle();
    expect(
      tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Hold order')).onPressed,
      isNotNull,
    );
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Preview price')).onPressed,
      isNull,
    );
    await tester.tap(find.text('Hold order'));
    await tester.pumpAndSettle();
    expect(transport.requests.any((r) => r.method == 'POST' && r.path == M1Routes.holds), isTrue);
  });

  testWidgets(
    'expired manager restore presents current pricing differences first',
    (tester) async {
      final transport = _HoldTransport()
        ..failHold = false
        ..holdStatus = 'expired';
      final api = M1PosApiClient(
        transport: transport,
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(
          deviceId: 'd',
          deviceToken: 't',
          sessionToken: 's',
        ),
      );
      await tester.pumpWidget(
        PicPosMaterialApp(
          settings: PicPosAppSettings(locale: const Locale('en')),
          title: (_) => 'test',
          home: Scaffold(body: SalePage(apiOverride: api)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.pause_circle_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Restore expired hold as a new hold'));
      await tester.pumpAndSettle();
      expect(find.text('Current pricing differences'), findsOneWidget);
      expect(find.textContaining('2 → 10'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(
        transport.requests.any(
          (r) =>
              r.path == M1Routes.holdRestore('saved-hold-1') &&
              (r.body as Map)['acceptRepricing'] == true,
        ),
        isTrue,
      );
    },
  );

  testWidgets('a resumed hold can be paid: the Pay button is shown', (
    tester,
  ) async {
    final transport = _HoldTransport()..failHold = false;
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'd',
        deviceToken: 't',
        sessionToken: 's',
      ),
    );
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'test',
        home: Scaffold(body: SalePage(apiOverride: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.pause_circle_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit hold'));
    await tester.pumpAndSettle();
    expect(find.text('Save hold changes'), findsOneWidget);
    expect(find.text('Preview price'), findsNothing);
    expect(find.text('Pay'), findsOneWidget);
  });

  testWidgets('active resume locks and edits the original hold', (tester) async {
    final transport = _HoldTransport()..failHold = false;
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'test',
        home: Scaffold(body: SalePage(apiOverride: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.pause_circle_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Resume hold'));
    await tester.pumpAndSettle();
    expect(transport.requests.any((r) => r.path == M1Routes.holdLock('saved-hold-1')), isTrue);
    expect(transport.requests.any((r) => r.path == M1Routes.holdRestore('saved-hold-1')), isFalse);
    expect(find.text('Save hold changes'), findsOneWidget);
  });

  testWidgets('old-price override follows bootstrap permission and requires a reason', (tester) async {
    final transport = _HoldTransport()..failHold = false;
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'test',
        home: Scaffold(body: SalePage(apiOverride: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.pause_circle_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit hold'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save hold changes'));
    await tester.pumpAndSettle();
    expect(find.text('Permission to keep the original price is available.'), findsOneWidget);
    expect(find.textContaining('Discount 1 → 2'), findsOneWidget);
    await tester.tap(find.text('Keep original price'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason for keeping the original price.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog).last, matching: find.byType(TextField)),
      'approved exception',
    );
    await tester.tap(find.text('Keep original price'));
    await tester.pumpAndSettle();
    final update = transport.requests.lastWhere(
      (r) => r.method == 'PUT' && r.path == M1Routes.hold('saved-hold-1'),
    );
    expect((update.body as Map)['keepOldPrice'], true, reason: '${update.body}');
    expect((update.body as Map)['priceReason'], 'approved exception');
  });

  testWidgets('cancellation sends the entered nonblank reason', (tester) async {
    final transport = _HoldTransport()..failHold = false;
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'd',
        deviceToken: 't',
        sessionToken: 's',
      ),
    );
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (_) => 'test',
        home: Scaffold(body: SalePage(apiOverride: api)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.pause_circle_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cancel hold'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(TextField),
      ),
      'customer changed mind',
    );
    await tester.tap(find.text('Cancel hold').last);
    await tester.pumpAndSettle();
    final cancellation = transport.requests.singleWhere(
      (r) => r.path == M1Routes.holdCancel('saved-hold-1'),
    );
    expect((cancellation.body as Map)['reason'], 'customer changed mind');
    expect((cancellation.body as Map)['version'], 1);
  });
}
