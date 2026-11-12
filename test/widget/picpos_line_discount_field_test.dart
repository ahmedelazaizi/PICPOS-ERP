// Item 7 — PicPos invoice form (purchase) line discount: amount OR percent.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/line_discount.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_line_discount_field.dart';

PicPosInvoiceLine line({double discount = 0}) => PicPosInvoiceLine(
      productId: 7,
      productName: 'p',
      quantity: 2,
      unitPrice: 50, // subtotal 100
      taxRate: 15,
      taxEnabled: true,
      discount: discount,
    );

void main() {
  group('totals / tax / rounding both ways', () {
    test('percent → amount → same net and tax as typing the amount', () {
      for (final pct in [10.0, 12.5, 33.333, 0.5, 100.0]) {
        final amount = lineDiscountAmountFromPercentInput(
            lineSubtotal: 100, percent: pct);
        final viaPct = line(discount: amount);
        final viaAmount = line(discount: amount);
        expect(viaPct.lineNet, viaAmount.lineNet);
        expect(viaPct.taxAmount, viaAmount.taxAmount);
        expect(viaPct.appliedDiscount, amount);
      }
      final l = line(
          discount:
              lineDiscountAmountFromPercentInput(lineSubtotal: 100, percent: 10));
      expect(l.appliedDiscount, 10);
      expect(l.lineNet, 90);
      expect(l.taxAmount, 13.5); // tax on the net-of-discount base
      expect(l.lineTotalWithTax, 103.5);
    });

    test('amount → percent display and back reproduces the amount', () {
      for (final amount in [7.77, 0.01, 33.33, 100.0]) {
        final pct = lineDiscountPercentOfAmount(lineSubtotal: 100, amount: amount);
        expect(
            lineDiscountAmountFromPercentInput(lineSubtotal: 100, percent: pct),
            amount);
      }
    });

    test('bounds: >100% clamps, negative/zero → 0', () {
      expect(
          lineDiscountAmountFromPercentInput(lineSubtotal: 100, percent: 250),
          100);
      expect(
          lineDiscountAmountFromPercentInput(lineSubtotal: 100, percent: -5), 0);
      expect(line(discount: 500).appliedDiscount, 100,
          reason: 'amount mode is clamped to the line total as before');
    });
  });

  group('PicPosLineDiscountField', () {
    Future<List<double>> pump(WidgetTester tester) async {
      final got = <double>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 200,
            child: PicPosLineDiscountField(
              line: line(),
              onChanged: got.add,
            ),
          ),
        ),
      ));
      return got;
    }

    testWidgets('amount mode passes the typed amount through', (tester) async {
      final got = await pump(tester);
      await tester.enterText(find.byType(TextField), '12.5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(got, [12.5]);
    });

    testWidgets('toggle to % converts the typed percent to an amount',
        (tester) async {
      final got = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('discount_mode_7')));
      await tester.pump();
      expect(find.text('%'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '10');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(got, [10.0]); // 10% of 100
      await tester.enterText(find.byType(TextField), '33.333');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(got.last, 33.333, reason: 'currency precision is 3 decimals');
    });
  });
}
