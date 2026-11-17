import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/sales/pos_invoice_calculator.dart';
import 'package:picpos_pos/screens/quick_sale/sale_totals_panel.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);
  for (final inclusive in [false, true]) {
    testWidgets(
      'display preserves calculator values with inclusive=$inclusive, exemption and discount',
      (tester) async {
        final preview = PosInvoiceCalculator.calculate(
          lines: const [
            PosSaleLine(
              productId: 1,
              quantity: 3,
              unitPrice: 1.25,
              taxRate: 16,
            ),
            PosSaleLine(
              productId: 2,
              quantity: 2,
              unitPrice: 2.3,
              taxRate: 16,
              taxExempt: true,
            ),
          ],
          pricesIncludeTax: inclusive,
          decimals: 3,
          invoiceDiscountAmount: .375,
        ).toPreviewFields(pricesIncludeTax: inclusive);
        String money(Object? amount) => (amount as num).toStringAsFixed(3);
        setSurface(tester, kPhone);
        await tester.pumpWidget(
          PicPosMaterialApp(
            settings: PicPosAppSettings(locale: const Locale('en')),
            title: (_) => 'Test',
            home: Scaffold(
              body: SaleTotalsPanel(
                preview: preview,
                formatMoney: money,
                estimated: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final panel = tester.widget<PicPosTotalsPanel>(
          find.byType(PicPosTotalsPanel),
        );
        expect(panel.rows.map((row) => row.value), [
          money(preview['subtotal']),
          money(preview['discount']),
          money(preview['tax']),
        ]);
        expect(panel.total, money(preview['total']));
        for (final key in ['subtotal', 'discount', 'tax', 'total']) {
          expect(find.text(money(preview[key])), findsWidgets);
        }
        expect(find.text('Estimated'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
