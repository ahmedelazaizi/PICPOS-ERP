// Item 7 — line discount by AMOUNT: exact conversion to the stored percent.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/line_discount.dart';

CartItemEntity item(double qty, double price, double pct, {double tax = 0}) =>
    CartItemEntity(
      productId: 1,
      productName: 'p',
      productCode: 'c',
      quantity: qty,
      unitPrice: price,
      discountPercent: pct,
      taxRate: tax,
    );

void main() {
  test('amount → percent → amount reproduces the amount exactly', () {
    for (final (qty, price, amount) in [
      (3.0, 33.33, 7.77),
      (1.0, 99.99, 0.01),
      (7.0, 5.0, 35.0),
      (2.5, 12.4, 3.1),
      (1.0, 3.0, 1.0), // 33.333…% — rounding must still give 1.00
      (13.0, 7.77, 50.5),
    ]) {
      final base = item(qty, price, 0);
      final r = lineDiscountPercentFromAmount(
          lineSubtotal: base.subtotal, amount: amount);
      expect(r.isOk, isTrue, reason: '$qty×$price − $amount');
      final line = item(qty, price, r.percent!);
      expect(line.discountAmount, amount,
          reason: 'derived discount must equal the typed amount');
      expect(line.totalBeforeTax, closeTo(base.subtotal - amount, 1e-9));
    }
  });

  test('tax is computed on the net-of-discount base', () {
    final base = item(2, 50, 0, tax: 15); // 100
    final r = lineDiscountPercentFromAmount(
        lineSubtotal: base.subtotal, amount: 20);
    final line = item(2, 50, r.percent!, tax: 15);
    expect(line.totalBeforeTax, 80);
    expect(line.calculatedTaxAmount, 12); // 15% of 80
  });

  test('validation: negative, above line total, zero total', () {
    expect(
        lineDiscountPercentFromAmount(lineSubtotal: 100, amount: -1).error,
        LineDiscountAmountError.negative);
    expect(
        lineDiscountPercentFromAmount(lineSubtotal: 100, amount: 100.5).error,
        LineDiscountAmountError.aboveLineTotal);
    expect(lineDiscountPercentFromAmount(lineSubtotal: 0, amount: 5).error,
        LineDiscountAmountError.zeroLineTotal);
    expect(lineDiscountPercentFromAmount(lineSubtotal: 100, amount: 100).percent,
        100);
    expect(lineDiscountPercentFromAmount(lineSubtotal: 100, amount: 0).percent,
        0);
  });

  test('percent → amount helper matches the entity', () {
    final line = item(3, 33.33, 12.5);
    expect(
        lineDiscountAmountFromPercent(
            lineSubtotal: line.subtotal, percent: 12.5),
        line.discountAmount);
  });
}
