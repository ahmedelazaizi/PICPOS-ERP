import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_pos/screens/sale_page.dart';

import 'fake_desktop.dart';
import 'support.dart';

const _rejection = 'رفض جهاز المكتب الطلب. تجاوز العميل عميل آجل Phone Credit '
    'الحد الائتماني المسموح به (25.00). الرصيد الحالي: 10.00. '
    'المبلغ الآجل الجديد: 20.00. مقدار التجاوز: 5.00';

Finder get _mainAction => find.byType(FilledButton).first;

Future<void> _scan(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.enterText(find.byType(TextField).first, '111');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestFonts);

  // DEFECT-076: one/many, scan/stepper/typed edits, preview/create wire bodies.
  for (final quantity in [1, 2, 5]) {
    testWidgets('DEFECT-076 quantity $quantity preserves the unit factor in preview and sale', (tester) async {
      final desktop = FakeDesktop();
      setSurface(tester, kPhone);
      await pumpSale(tester, () => SalePage(apiOverride: desktop.api()));
      await tester.pumpAndSettle();
      await _scan(tester, quantity);
      await tester.tap(find.byKey(const Key('cart.summary')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase quantity').first);
      await tester.pump();
      await tester.tap(find.byTooltip('Decrease quantity').first);
      await tester.pump();
      await tester.tap(find.text('$quantity.0').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '$quantity');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview price'));
      await tester.pumpAndSettle();
      await payCash(tester);
      final bodies = desktop.requests.where((r) => r.path == M1Routes.sales)
          .map((r) => r.body as Map).toList();
      expect(bodies, hasLength(2));
      for (final body in bodies) {
        final line = (body['items'] as List).single as Map;
        expect(line['quantity'], quantity);
        expect(line['quantityInBase'], 1,
            reason: 'base units per sale unit, not total line quantity');
        expect(line['unitPrice'], 100);
        if (body['dryRun'] != true) expect(line['total'], quantity * 100);
      }
      expect(tester.takeException(), isNull);
    });
  }

  // DEFECT-077: text scale × direction × keyboard, with a real server rejection.
  for (final scale in [0.85, 1.0, 1.3]) {
    for (final locale in [const Locale('ar'), const Locale('en')]) {
      for (final inset in [0.0, 260.0]) {
        testWidgets('DEFECT-077 $scale ${locale.languageCode} keyboard=$inset no overflow', (tester) async {
          final desktop = FakeDesktop()..saleFailures.add(ApiError.fromResponse(
            422, jsonEncode({'error': 'credit_limit_exceeded', 'message': _rejection})));
          setSurface(tester, const Size(360, 640));
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pumpSale(tester, () => SalePage(apiOverride: desktop.api()), locale: locale);
          await tester.pumpAndSettle();
          await _scan(tester, 2);
          await tester.tap(find.byKey(const Key('cart.summary')));
          await tester.pumpAndSettle();
          await tester.ensureVisible(_mainAction);
          await tester.tap(_mainAction);
          await tester.pumpAndSettle();
          await tester.tap(_mainAction);
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(FilledButton,
              locale.languageCode == 'ar' ? 'تأكيد الدفع' : 'Confirm payment'));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('sale.error.text')), findsOneWidget);
          expect(tester.takeException(), isNull);
          tester.view.viewInsets = FakeViewPadding(bottom: inset);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.ensureVisible(_mainAction);
          expect(_mainAction.hitTestable(), findsOneWidget,
              reason: 'payment remains reachable even with the IME');
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
