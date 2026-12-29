// تفسير عمود `sales_invoice_items.discount`: نسبة، ومبلغٌ حين لا تصحّ نسبة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/utils/sold_line_discount.dart';

void main() {
  double amount(double quantity, double price, double stored, double total,
          {double tax = 0, double? of}) =>
      soldLineDiscountAmount(
          quantity: quantity,
          unitPrice: price,
          discount: stored,
          total: total,
          taxAmount: tax,
          ofQuantity: of);

  group('نسبة', () {
    test('10% من 4 × 5.000 = 2.000، بضريبة مضافة وشاملة وبلا ضريبة', () {
      expect(amount(4, 5, 10, 18), 2);
      expect(amount(4, 5, 10, 20.88, tax: 2.88), 2);
      expect(amount(4, 5, 10, 18, tax: 2.483), 2);
    });

    test('خصم الفاتورة فوقه لا يدخل في خصم السطر', () {
      expect(amount(4, 5, 10, 16.2), 2);
    });

    test('سطر كبير: 10% من 1000.000 = 100.000 لا 10.000', () {
      expect(amount(10, 100, 10, 900), 100);
      expect(amount(10, 100, 10, 1044, tax: 144), 100);
      expect(amount(10, 100, 10, 810), 100);
      // بضريبة 10%: الإجمالي 990.000 ينقص عن 1000.000 بعشرةٍ مصادفةً.
      expect(amount(10, 100, 10, 990, tax: 90), 100);
    });

    test('سطر لا يظهر الخصم في إجماليه يبقى نسبة', () {
      expect(amount(10, 100, 10, 1000), 100);
    });

    test('قيمة السطر تُقرَّب قبل خصمها كما في الفاتورة', () {
      // 0.25 × 1.002 = 0.2505 ← 0.251، ونصفُه 0.126.
      expect(amount(0.25, 1.002, 50, 0.125), 0.126);
    });

    test('جزء من السطر: 1 من 4', () {
      expect(amount(4, 5, 10, 18, of: 1), 0.5);
    });
  });

  group('مبلغ', () {
    test('7.500 على 200.000: النسبة تخصم 15.000 والسطر نقص 7.500', () {
      expect(amount(4, 50, 7.5, 192.5), 7.5);
      expect(amount(4, 50, 7.5, 223.3, tax: 30.8), 7.5);
      expect(amount(4, 50, 7.5, 192.5, of: 2), 3.75);
    });

    test('فوق 100 لا يكون نسبة', () {
      expect(amount(10, 100, 150, 850), 150);
    });
  });

  test('الحدّ: مبلغ دون 100.000 أو بسعر شامل يُقرأ نسبة، والصفر صفر', () {
    expect(amount(4, 5, 3, 17), 0.6);
    expect(amount(4, 50, 7.5, 192.5, tax: 26.552), 15);
    expect(amount(4, 5, 0, 18), 0);
  });
}
