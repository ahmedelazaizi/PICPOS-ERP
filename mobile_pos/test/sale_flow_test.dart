import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/sale_page.dart';
import 'package:picpos_pos/screens/sale_receipt_page.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'support.dart';

class _Transport implements ApiTransport {
  @override
  TransportKind get kind => TransportKind.lan;
  @override
  Uri get baseUri => Uri.parse('https://fake.local');
  bool failCreate = false;
  bool mismatchCreate = false;
  bool emptyCatalog = false;
  bool hasOpenShift = true;
  final keys = <String>[];
  final requests = <ApiRequest>[];
  @override
  Future<ApiResponse> send(ApiRequest request) async {
    requests.add(request);
    if (request.method == 'GET' && request.path == M1Routes.shiftCurrent) {
      return ApiResponse(
        200,
        jsonEncode({
          'shift': hasOpenShift
              ? {
                  'globalId': 'shift-live',
                  'status': 'open',
                  'startTime': '2026-01-01T08:00:00Z',
                  'openingBalance': 0,
                  'branchId': 3,
                }
              : null,
        }),
      );
    }
    if (request.method == 'GET') {
      return ApiResponse(
        200,
        jsonEncode({
          'branch': {'id': 3, 'code': 'B3'},
          'warehouse': {'id': 4},
          'user': {'id': 5},
          'paymentMethods': ['cash'],
          'policy': {'pricesIncludeTax': true, 'terminalId': 7},
          'decimals': 2,
          'safes': [
            {'id': 9, 'name': 'Cash', 'safeType': 'cash'},
          ],
          'catalog': emptyCatalog
              ? []
              : [
                  {
                    'id': 11,
                    'code': 'SKU',
                    'name': 'Tea',
                    'barcode': '123',
                    'salePrice': 100,
                    'taxRate': 10,
                    'taxExempt': false,
                    'units': [],
                  },
                ],
        }),
      );
    }
    if (request.body is Map && (request.body as Map)['dryRun'] == true) {
      return ApiResponse(
        200,
        jsonEncode({
          'subtotal': 100,
          'tax': 10,
          'total': 110,
          'pricesIncludeTax': false,
          'items': [
            {
              'productId': 11,
              'quantity': 1,
              'unitPrice': 100,
              'total': 110,
              'taxRate': 10,
              'taxAmount': 10,
              'quantityInBase': 1,
            },
          ],
        }),
      );
    }
    keys.add(request.headers['x-idempotency-key']!);
    if (failCreate) throw Exception('network');
    if (mismatchCreate) {
      mismatchCreate = false;
      throw ApiError.fromResponse(
        422,
        jsonEncode({
          'error': 'totals_mismatch',
          'code': 'totals_mismatch',
          'message': 'Server totals do not match the preview.',
        }),
      );
    }
    return ApiResponse(
      200,
      jsonEncode({
        'invoiceNumber': 'INV-1',
        'receipt': {'invoiceNumber': 'INV-1', 'total': 110},
      }),
    );
  }
}

void main() {
  setUpAll(loadTestFonts);
  testWidgets(
    'catalog preview create receipt, same retry key and cart retained after failure',
    (tester) async {
      final transport = _Transport();
      final api = M1PosApiClient(
        transport: transport,
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(
          deviceId: 'fake-device',
          deviceToken: 'fake-device-token',
          sessionToken: 'fake-session-token',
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
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byType(SalePage), findsOneWidget);
      expect(
        tester.widget<SalePage>(find.byType(SalePage)).apiOverride,
        same(api),
      );
      expect(
        transport.requests.map((request) => request.path),
        contains(M1Routes.posBootstrap),
      );
      final parsedBootstrap = await api.bootstrap();
      expect(parsedBootstrap.catalog.items, hasLength(1));
      expect(
        find.text('Tea'),
        findsOneWidget,
        reason:
            'bootstrap requests: ${transport.requests.map((request) => request.path).toList()}, error: ${find.textContaining('Exception')}',
      );
      await tester.tap(find.byKey(const ValueKey('product-11')));
      await tester.pump();
      expect(find.text('Preview price'), findsOneWidget);
      await tester.tap(find.text('Preview price'));
      await tester.pumpAndSettle();
      final previewRequest = transport.requests.lastWhere(
        (request) =>
            request.method == 'POST' &&
            request.body is Map &&
            (request.body as Map)['dryRun'] == true,
      );
      expect((previewRequest.body as Map)['pricesIncludeTax'], isTrue);
      expect(find.descendant(of: find.byType(PicPosStickyActionBar), matching: find.text('110.00')), findsOneWidget);
      transport.failCreate = true;
      await payCash(tester);
      expect(find.text('1.0 × 100'), findsOneWidget);
      expect(transport.keys, hasLength(1));
      transport.failCreate = false;
      await payCash(tester);
      final createRequest = transport.requests.lastWhere(
        (request) =>
            request.method == 'POST' &&
            request.body is Map &&
            (request.body as Map)['dryRun'] != true,
      );
      expect((createRequest.body as Map)['pricesIncludeTax'], isTrue);
      expect((createRequest.body as Map)['shiftGlobalId'], 'shift-live');
      expect(transport.keys, hasLength(2));
      expect(transport.keys[0], transport.keys[1]);
      // The receipt is a full screen now (see sale_receipt_test.dart).
      expect(find.byType(SaleReceiptPage), findsOneWidget);
      expect(find.text('Receipt INV-1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SaleReceiptPage),
          matching: find.text('110.00'),
        ),
        findsWidgets,
      );
    },
  );

  testWidgets('totals mismatch discards preview and starts a fresh sale', (
    tester,
  ) async {
    final transport = _Transport()..mismatchCreate = true;
    final api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'mismatch-device',
        deviceToken: 'mismatch-token',
        sessionToken: 'mismatch-session',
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
    await tester.tap(find.byKey(const ValueKey('product-11')));
    await tester.pump();
    await tester.tap(find.text('Preview price'));
    await tester.pumpAndSettle();
    final stalePreview = transport.requests.lastWhere(
      (request) =>
          request.method == 'POST' &&
          request.body is Map &&
          (request.body as Map)['dryRun'] == true,
    );
    final staleGlobalId = (stalePreview.body as Map)['globalId'];
    await payCash(tester);

    expect(
      find.text('Prices or tax changed; preview the price again, then pay'),
      findsOneWidget,
    );
    expect(find.text('Preview price'), findsOneWidget);
    expect(find.descendant(of: find.byType(PicPosStickyActionBar), matching: find.text('110.00')), findsNothing);
    final rejectedKey = transport.keys.single;

    await tester.tap(find.text('Preview price'));
    await tester.pumpAndSettle();
    final refreshedPreview = transport.requests.lastWhere(
      (request) =>
          request.method == 'POST' &&
          request.body is Map &&
          (request.body as Map)['dryRun'] == true,
    );
    expect((refreshedPreview.body as Map)['globalId'], isNot(staleGlobalId));
    await payCash(tester);

    expect(transport.keys, hasLength(2));
    expect(transport.keys.last, isNot(rejectedKey));
    expect(find.byType(SaleReceiptPage), findsOneWidget);
    expect(find.text('Receipt INV-1'), findsOneWidget);
  });

  for (final size in <Size>[const Size(411, 891), const Size(1024, 768)]) {
    for (final locale in <Locale>[const Locale('ar'), const Locale('en')]) {
      testWidgets(
        'preview summary is visible and above pay at $size in ${locale.languageCode}',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final transport = _Transport();
          final api = M1PosApiClient(
            transport: transport,
            headers: const ApiHeaderBuilder(appVersion: 'test'),
            credentials: const ApiCredentials(
              deviceId: 'device',
              deviceToken: 'token',
              sessionToken: 'session',
            ),
          );
          await tester.pumpWidget(
            PicPosMaterialApp(
              settings: PicPosAppSettings(locale: locale),
              title: (locale) => 'Test',
              home: Scaffold(body: SalePage(apiOverride: api)),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('product-11')));
          await tester.pump();
          await tester.tap(
            find.text(
              locale.languageCode == 'ar' ? 'معاينة السعر' : 'Preview price',
            ),
          );
          await tester.pumpAndSettle();

          final labels = locale.languageCode == 'ar'
              ? <String>['المجموع', 'الضريبة', 'الإجمالي']
              : <String>['Subtotal', 'Tax', 'Total'];
          final viewport = Offset.zero & size;
          final payButton = find.text(
            locale.languageCode == 'ar' ? 'الدفع' : 'Pay',
          );
          expect(payButton, findsOneWidget);
          final payRect = tester.getRect(payButton);
          for (final label in labels) {
            final finder = find.text(label);
            expect(finder, findsOneWidget, reason: '$label must be visible');
            final rect = tester.getRect(finder);
            expect(
              viewport.contains(rect.topLeft) &&
                  viewport.contains(rect.bottomRight),
              isTrue,
            );
            expect(rect.bottom, lessThanOrEqualTo(payRect.top));
          }
          expect(find.descendant(of: find.byType(PicPosStickyActionBar), matching: find.text('110.00')), findsOneWidget);
        },
      );
    }
  }

  testWidgets('connected empty catalog has a live empty-state message', (
    tester,
  ) async {
    final transport = _Transport()..emptyCatalog = true;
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
        title: (locale) => 'Test',
        home: Scaffold(body: SalePage(apiOverride: api)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('No items are available for this branch yet.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'checkout is blocked and links to shifts when there is no open shift',
    (tester) async {
      final transport = _Transport()..hasOpenShift = false;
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
          title: (_) => 'Test',
          home: Scaffold(body: SalePage(apiOverride: api)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('product-11')));
      await tester.pump();
      await tester.tap(find.text('Preview price'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'A confirmed open shift is required before checkout. Open the Shift tab.',
        ),
        findsWidgets,
      );
      expect(transport.requests.where((r) => r.method == 'POST'), isEmpty);
    },
  );

  testWidgets('no session does not expose sale or checkout', (tester) async {
    await tester.pumpWidget(
      PicPosMaterialApp(
        settings: PicPosAppSettings(),
        title: (locale) => 'Test',
        home: const Scaffold(body: SalePage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<FilledButton>(find.byType(FilledButton))
          .every((b) => b.onPressed == null),
      isTrue,
    );
  });
}
