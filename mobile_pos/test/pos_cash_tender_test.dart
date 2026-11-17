import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_pos/sales/pos_cash_tender.dart';
import 'package:picpos_pos/sales/pos_invoice_calculator.dart';
import 'package:picpos_pos/sales/pos_payment.dart';

PosPayment cash({double? tendered}) => PosPayment(
      method: 'cash',
      tendered: tendered,
      parts: const [PosPaymentPart(method: 'cash', amount: 12.5, safeId: 9)],
    );

void main() {
  group('PosCashTender', () {
    test('change is tendered − due at three places, never negative', () {
      expect(PosCashTender.change(20, 12.5), 7.5);
      expect(PosCashTender.change(12.5, 12.5), 0);
      expect(PosCashTender.change(0.3, 0.1), 0.2, reason: 'no float drift');
      expect(PosCashTender.change(10, 12.5), 0);
    });

    test('below-due follows the server tolerance (half a fils)', () {
      expect(PosCashTender.isBelowDue(12.4996, 12.5), isFalse);
      expect(PosCashTender.isBelowDue(12.499, 12.5), isTrue);
      expect(PosCashTender.shortBy(10, 12.5), 2.5);
    });
  });

  group('PosPayment tendered', () {
    test('cash sends tendered, keeps paid = due, never sends change or a notes tag', () {
      final payload = cash(tendered: 20).payload(12.5, online: true);
      expect(payload['tendered'], 20);
      expect(payload['paid'], 12.5);
      expect(payload['cashAmount'], 12.5);
      expect(payload.containsKey('change'), isFalse);
      expect('${payload['notes']}', isNot(contains('picpos_cash_tender')));
    });

    test('omitted tender keeps the legacy payload', () {
      expect(cash().payload(12.5, online: true).containsKey('tendered'), isFalse);
    });

    test('a short or invalid tender is refused before sending', () {
      expect(() => cash(tendered: 10).payload(12.5, online: true),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', 'paymentTenderBelowDue')));
      expect(() => cash(tendered: double.nan).payload(12.5, online: true),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', 'paymentTenderInvalid')));
    });

    test('mixed never carries tendered', () {
      final mixed = PosPayment(method: 'mixed', tendered: 50, parts: const [
        PosPaymentPart(method: 'cash', amount: 5, safeId: 9),
        PosPaymentPart(method: 'card', amount: 7.5, safeId: 8),
      ]);
      expect(mixed.payload(12.5, online: true).containsKey('tendered'), isFalse);
    });
  });

  group('PosInvoiceCalculator with an edited price / line discount', () {
    PosSaleLine line({double price = 90, double qty = 2, double discount = 0}) => PosSaleLine(
        productId: 1, quantity: qty, unitPrice: price, discountPercent: discount, taxRate: 16);

    test('edited price, tax added on top', () {
      final t = PosInvoiceCalculator.calculate(
          lines: [line()], pricesIncludeTax: false, decimals: 3);
      expect((t.subtotal, t.tax, t.total), (180.0, 28.8, 208.8));
    });

    test('edited price, tax-inclusive extraction', () {
      final t = PosInvoiceCalculator.calculate(
          lines: [line()], pricesIncludeTax: true, decimals: 3);
      expect((t.subtotal, t.tax, t.total), (155.172, 24.828, 180.0));
    });

    test('discount is applied before tax (pinned for when the server accepts it)', () {
      final t = PosInvoiceCalculator.calculate(
          lines: [line(price: 100, qty: 1, discount: 5)],
          pricesIncludeTax: false,
          decimals: 3);
      expect((t.discount, t.tax, t.total), (5.0, 15.2, 110.2));
    });
  });
}
