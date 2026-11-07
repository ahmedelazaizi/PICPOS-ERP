import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/sales/pos_invoice_calculator.dart';

void main() {
  const line = PosSaleLine(
    productId: 1,
    quantity: 1,
    unitPrice: 2.5,
    taxRate: 16,
  );

  test('inclusive tax extracts line net and tax at configured precision', () {
    final result = PosInvoiceCalculator.calculate(
      lines: const [line],
      pricesIncludeTax: true,
      decimals: 3,
    );

    expect(result.items.single['total'], 2.5);
    expect(result.items.single['taxAmount'], 0.345);
    expect(result.total, 2.5);
    expect(result.tax, 0.345);
    expect(result.items.single['net'], 2.155);
  });

  test('exclusive tax adds tax to line amount', () {
    final result = PosInvoiceCalculator.calculate(
      lines: const [line],
      pricesIncludeTax: false,
      decimals: 3,
    );

    expect(result.total, 2.9);
    expect(result.tax, 0.4);
  });

  test('percentage line discount and fixed invoice discount are rounded', () {
    final result = PosInvoiceCalculator.calculate(
      lines: const [
        PosSaleLine(
          productId: 2,
          quantity: 2,
          unitPrice: 10,
          taxRate: 10,
          discountPercent: 10,
        ),
      ],
      pricesIncludeTax: false,
      decimals: 2,
      invoiceDiscountAmount: 1,
    );

    expect(result.subtotal, 20);
    expect(result.discount, 3);
    expect(result.tax, 1.7);
    expect(result.total, 18.7);
  });

  test('multi-line invoice distributes discount remainder consistently', () {
    final result = PosInvoiceCalculator.calculate(
      lines: const [
        PosSaleLine(productId: 3, quantity: 1, unitPrice: 10, taxRate: 10),
        PosSaleLine(productId: 4, quantity: 2, unitPrice: 3.33, taxRate: 5),
      ],
      pricesIncludeTax: false,
      decimals: 2,
      invoiceDiscountAmount: 1.01,
    );

    expect(result.subtotal, 16.66);
    expect(result.discount, 1.01);
    expect(result.items.map((item) => item['total']).toList(), [10.33, 6.57]);
    expect(result.tax, 1.25);
    expect(result.total, 16.9);
  });

  test('tax exempt item has no tax even with a tax rate', () {
    final result = PosInvoiceCalculator.calculate(
      lines: const [
        PosSaleLine(
          productId: 5,
          quantity: 1,
          unitPrice: 10,
          taxRate: 15,
          taxExempt: true,
        ),
      ],
      pricesIncludeTax: false,
      decimals: 2,
    );

    expect(result.tax, 0);
    expect(result.total, 10);
  });
}
