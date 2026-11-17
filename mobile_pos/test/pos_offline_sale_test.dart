import 'dart:convert';
import 'support.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/l10n/strings.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

class _DesktopTransport implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://desktop.test');

  bool failBootstrap = false;
  bool failCreate = false;
  int bootstrapCalls = 0;
  int creates = 0;
  final keys = <String>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.method == 'GET' && request.path == M1Routes.shiftCurrent) {
      return const ApiResponse(
        200,
        '{"shift":{"globalId":"shift-offline-test","status":"open","startTime":"2026-01-01T08:00:00Z","openingBalance":0,"branchId":3}}',
      );
    }
    if (request.method == 'GET') {
      bootstrapCalls++;
      if (failBootstrap) throw ApiError.network(StateError('offline'));
      return ApiResponse(
        200,
        jsonEncode({
          'branch': {'id': 3, 'code': 'B3'},
          'warehouse': {'id': 4},
          'user': {'id': 5},
          'paymentMethods': ['cash'],
          'pricesIncludeTax': false,
          'policy': {'pricesIncludeTax': false, 'decimals': 2, 'terminalId': 7},
          'decimals': 2,
          'safes': [
            {'id': 9, 'safeType': 'cash'},
          ],
          'catalog': [
            {
              'id': 11,
              'globalId': 'global-11',
              'code': 'SKU-11',
              'name': 'Tea',
              'barcode': '0123',
              'unitId': 2,
              'salePrice': 10,
              'taxRate': 10,
              'taxCategory': 'standard',
              'taxExempt': false,
            },
          ],
        }),
      );
    }
    final body = (request.body as Map).cast<String, Object?>();
    if (body['dryRun'] == true) {
      throw StateError('Offline preview should be local in this test.');
    }
    creates++;
    keys.add(request.headers['x-idempotency-key']!);
    if (failCreate) throw ApiError.network(StateError('offline create'));
    return ApiResponse(
      200,
      jsonEncode({
        'invoiceNumber': 'INV-1',
        'receipt': {'invoiceNumber': 'INV-1', 'total': 11},
      }),
    );
  }
}

M1PosApiClient _api(_DesktopTransport transport) => M1PosApiClient(
  transport: transport,
  headers: const ApiHeaderBuilder(appVersion: 'test'),
  credentials: const ApiCredentials(
    deviceId: 'test-device',
    deviceToken: 'token',
    sessionToken: 'session',
  ),
);

Future<void> _showSale(
  WidgetTester tester, {
  required M1PosApiClient api,
  required PosHoldsStore store,
}) async {
  await tester.pumpWidget(
    PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 'Test',
      home: Scaffold(
        body: SalePage(apiOverride: api, localStoreOverride: store),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('every cashier string has non-empty Arabic and English values', () {
    expect(S.table.coverageProblems(), isEmpty);
    expect(S.table.entries['offlineStatus'], ('غير متصل', 'Offline'));
  });

  testWidgets('badge tracks failed reachability and successful re-check', (
    tester,
  ) async {
    final transport = _DesktopTransport();
    final store = PosHoldsStore.memory();
    await _showSale(tester, api: _api(transport), store: store);

    expect(find.text('Online'), findsOneWidget);
    transport.failBootstrap = true;
    await tester.tap(find.byTooltip('Sync sales and check connection'));
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);

    transport.failBootstrap = false;
    await tester.tap(find.byTooltip('Sync sales and check connection'));
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);

    // One failed background probe is a blip, not «Offline»; two in a row are.
    transport.failBootstrap = true;
    await tester.pump(const Duration(seconds: 15));
    await tester.pump();
    expect(find.text('Online'), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(find.text('Offline'), findsOneWidget);

    transport.failBootstrap = false;
    await tester.tap(find.byTooltip('Sync sales and check connection'));
    await tester.pumpAndSettle();
    expect(find.text('Online'), findsOneWidget);
  });

  testWidgets('cached catalog supports local preview and queues cash sale', (
    tester,
  ) async {
    final transport = _DesktopTransport();
    final store = PosHoldsStore.memory();
    final api = _api(transport);
    await _showSale(tester, api: api, store: store);
    expect(find.text('Tea'), findsOneWidget);
    expect(
      await store.loadBootstrap(
        deviceId: 'test-device',
        ownerUserId: 5,
        branchId: 3,
      ),
      isNotNull,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    transport.failBootstrap = true;
    await _showSale(tester, api: api, store: PosHoldsStore(store.store));

    expect(find.text('Tea'), findsOneWidget);
    expect(find.textContaining('using saved catalog'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('product-11')));
    await tester.pump();
    await tester.tap(find.text('Preview price (local)'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(PicPosStickyActionBar), matching: find.text('11.00')), findsOneWidget);
    await payCash(tester);

    final rows = await store.salesFor(
      deviceId: 'test-device',
      ownerUserId: 5,
      branchId: 3,
    );
    expect(rows, hasLength(1));
    expect(rows.single.status, OutboxStatus.pending);
    expect(rows.single.payload['idempotencyKey'], isNotEmpty);
    expect(rows.single.payload['shiftGlobalId'], 'shift-offline-test');
    expect(
      rows.single.payload['sale'],
      containsPair('shiftGlobalId', 'shift-offline-test'),
    );
    expect(rows.single.payload['sale'], containsPair('paymentMethod', 'cash'));
    expect(rows.single.payload['sale'], containsPair('invoiceNumber', 'B3-T7-POS-1'));
    expect(find.text('Receipt B3-T7-POS-1'), findsOneWidget);
    expect(find.textContaining('LOCAL-'), findsNothing);
    expect(
      find.text('Saved on this phone — will be sent when connected'),
      findsOneWidget,
    );
    expect(transport.creates, 0);
  });
}
