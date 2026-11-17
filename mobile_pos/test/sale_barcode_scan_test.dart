import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _total = 1500;

/// Desktop stand-in: serves `_total` products page by page (stable order,
/// honest `hasMore`), exactly like `/api/m1/pos/bootstrap`.
class _PagedTransport implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://fake.local');
  final bootstrapPages = <int>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    if (request.path == M1Routes.shiftCurrent) {
      return ApiResponse(200, jsonEncode({'shift': null}));
    }
    final page = int.parse(request.query['page'] ?? '0');
    final size = int.parse(request.query['pageSize'] ?? '100');
    bootstrapPages.add(page);
    final from = page * size;
    return ApiResponse(
      200,
      jsonEncode({
        'branch': {'id': 3},
        'warehouse': {'id': 4},
        'user': {'id': 5},
        'paymentMethods': ['cash'],
        'policy': {'pricesIncludeTax': false},
        'safes': [
          {'id': 9, 'name': 'Cash', 'safeType': 'cash'},
        ],
        'catalog': [
          for (var i = from + 1; i <= _total && i <= from + size; i++)
            {
              'id': i,
              'code': 'C$i',
              'name': 'Item $i',
              'barcode': i == 1450 ? '0001450' : '${500000 + i}',
              'barcodes': i == 1300 ? ['ALT-1300'] : <String>[],
              'productUnits': i == 1200
                  ? [
                      {'name': 'carton', 'barcode': 'CTN-1200'},
                    ]
                  : <Map<String, Object?>>[],
              'salePrice': 10,
              'taxRate': 0,
              'taxExempt': false,
              'units': [],
            },
        ],
        'page': page,
        'pageSize': size,
        'hasMore': from + size < _total,
      }),
    );
  }
}

void main() {
  setUpAll(loadTestFonts);

  Future<_PagedTransport> openSalePage(WidgetTester tester) async {
    final transport = _PagedTransport();
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'scan-device',
        deviceToken: 'scan-token',
        sessionToken: 'scan-session',
      ),
    );
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(locale: const Locale('en')),
        title: (locale) => 'Test',
        home: Scaffold(body: SalePage(apiOverride: api)),
      ),
    );
    await tester.pumpAndSettle();
    return transport;
  }

  testWidgets('loads every catalog page, not just the first 100 products', (
    tester,
  ) async {
    final transport = await openSalePage(tester);

    expect(
      transport.bootstrapPages.toSet(),
      containsAll([0, 1, 2, 3, 4, 5]),
      reason: '1500 products need six 250-row pages',
    );
  });

  testWidgets('scanning a barcode of a late product shows exactly that product', (
    tester,
  ) async {
    await openSalePage(tester);

    await tester.enterText(find.byType(TextField).first, '${500000 + 1499}\r\n');
    await tester.pump();

    expect(find.text('Item 1499'), findsOneWidget);
    expect(find.byKey(const ValueKey('product-1499')), findsOneWidget);
    expect(find.byType(PicPosItemTile), findsOneWidget);
  });

  testWidgets('Arabic-Indic digits, alternate and unit barcodes all match', (
    tester,
  ) async {
    await openSalePage(tester);
    final field = find.byType(TextField).first;

    await tester.enterText(field, '٥٠١٤٠٠'); // 501400
    await tester.pump();
    expect(find.text('Item 1400'), findsOneWidget);

    await tester.enterText(field, 'ALT-1300');
    await tester.pump();
    expect(find.text('Item 1300'), findsOneWidget);

    await tester.enterText(field, 'CTN-1200');
    await tester.pump();
    expect(find.text('Item 1200'), findsOneWidget);
  });

  testWidgets('exact barcode with leading zeros wins over text search', (
    tester,
  ) async {
    await openSalePage(tester);

    await tester.enterText(find.byType(TextField).first, '0001450');
    await tester.pump();

    expect(find.byType(PicPosItemTile), findsOneWidget);
    expect(find.text('Item 1450'), findsOneWidget);
  });

  testWidgets('ten rapid identical HID submissions add ten units, not one', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await openSalePage(tester);
    final field = find.byType(TextField).first;
    for (var scan = 0; scan < 10; scan++) {
      await tester.enterText(field, '501499');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('10.0 × 10'), findsOneWidget);
    expect(find.text('Item 1499'), findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a non-barcode text still falls back to name search', (
    tester,
  ) async {
    await openSalePage(tester);

    await tester.enterText(find.byType(TextField).first, 'item 1499');
    await tester.pump();

    expect(find.text('Item 1499'), findsOneWidget);
  });
}
