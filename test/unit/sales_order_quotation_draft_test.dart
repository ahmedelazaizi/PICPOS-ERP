// مسوّدتا طلب البيع وعرض السعر: الحسابُ بثلاث خاناتِ JOD والتحقّق والاشتقاق.
//
// القيمُ المتوقَّعةُ محسوبةٌ يدوياً (لا بنسخ ناتج الدالة): الخصمُ قبل الضريبة،
// والضريبةُ على الصافي، والتقريبُ بثلاث خانات.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quotation_draft.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';

SalesDocumentLine _l(
  double q,
  double p, {
  double disc = 0,
  double tax = 0,
  bool exempt = false,
  double factor = 1,
}) =>
    SalesDocumentLine(
      productId: 1,
      productName: 'صنف',
      quantity: q,
      unitPrice: p,
      discountPercent: disc,
      taxRate: tax,
      taxExempt: exempt,
      unitFactor: factor,
    );

SalesOrderDraft _order(List<SalesDocumentLine> lines,
        {bool inclusive = false, int? customer = 7, int? warehouse = 2}) =>
    SalesOrderDraft(
      orderDate: DateTime(2026, 11, 15),
      customerId: customer,
      warehouseId: warehouse,
      pricesIncludeTax: inclusive,
      lines: lines,
    );

void main() {
  group('الحساب (ثلاث خانات، الخصم قبل الضريبة)', () {
    test('خصم نسبة وضريبة ١٦٪: الأرقام كما في ص٦', () {
      final t = SalesDocumentTotals.compute([
        _l(20, 25, tax: 16),
        _l(30, 10, disc: 5, tax: 16),
        _l(15, 71, tax: 16),
      ]);
      expect(t.subtotal, 1865.000);
      expect(t.discount, 15.000);
      expect(t.tax, 296.000); // 80 + 45.6 + 170.4 على الصافي بعد الخصم
      expect(t.grandTotal, 2146.000);
      expect(t.lineTotals, [580.000, 330.600, 1235.400]);
      expect(t.lineCount, 3);
      expect(t.quantityTotal, 65);
    });

    test('خصم بالقيمة يُحوَّل إلى نسبة ويعيد المبلغ نفسَه', () {
      final base = _l(3, 10, tax: 14);
      final withAmount = base.withDiscountAmount(4.5)!;
      expect(withAmount.discountPercent, closeTo(15, 1e-9));
      expect(withAmount.discountAmount, 4.500);
      final t = SalesDocumentTotals.compute([withAmount]);
      expect(t.discount, 4.500);
      expect(t.tax, 3.570); // 25.5 × 14%
      expect(t.grandTotal, 29.070);
    });

    test('خصمٌ أكبرُ من السطر أو سالب يُرفض ولا يغيّر السطر', () {
      final base = _l(1, 10);
      expect(base.withDiscountAmount(10.5), isNull);
      expect(base.withDiscountAmount(-1), isNull);
      expect(base.withDiscountAmount(10)!.discountPercent, 100);
    });

    test('ضريبة ٠ و١٤ و١٦٪ في مستندٍ واحد', () {
      final t = SalesDocumentTotals.compute([
        _l(1, 100, tax: 0),
        _l(1, 100, tax: 14),
        _l(1, 100, tax: 16),
      ]);
      expect(t.lineTaxes, [0.000, 14.000, 16.000]);
      expect(t.tax, 30.000);
      expect(t.grandTotal, 330.000);
    });

    test('سطرٌ معفى لا يُضرَب بنسبته المخزَّنة', () {
      final t = SalesDocumentTotals.compute([
        _l(2, 50, tax: 16, exempt: true),
        _l(2, 50, tax: 16),
      ]);
      expect(t.lineTaxes, [0.000, 16.000]);
      expect(t.grandTotal, 216.000);
    });

    test('كميات كسرية: ١٫٣٣٣ × ٣ بضريبة ١٦٪ وكمية الأساس', () {
      final line = _l(1.333, 3, tax: 16, factor: 12);
      expect(line.grossSubtotal, 3.999);
      expect(line.quantityInBase, 15.996);
      final t = SalesDocumentTotals.compute([line]);
      expect(t.tax, 0.640); // 3.999 × 16% = 0.63984
      expect(t.grandTotal, 4.639);
    });

    test('كمية ٠٫٣٧٥ بضريبة ١٤٪', () {
      final t = SalesDocumentTotals.compute([_l(0.375, 10, tax: 14)]);
      expect(t.subtotal, 3.750);
      expect(t.tax, 0.525);
      expect(t.grandTotal, 4.275);
    });

    test('غير شامل مقابل شامل للضريبة (١٤٪)', () {
      final exclusive =
          SalesDocumentTotals.compute([_l(10, 11.4, tax: 14)]);
      expect(exclusive.tax, 15.960);
      expect(exclusive.grandTotal, 129.960);

      final inclusive = SalesDocumentTotals.compute(
        [_l(10, 11.4, tax: 14)],
        pricesIncludeTax: true,
      );
      expect(inclusive.tax, 14.000); // 114 − 114/1.14
      expect(inclusive.grandTotal, 114.000);
      expect(inclusive.lineTotals, [114.000]);
    });

    test('شامل الضريبة مع خصم ١٠٪: الخصم قبل استخراج الضريبة', () {
      final t = SalesDocumentTotals.compute(
        [_l(10, 11.4, disc: 10, tax: 14)],
        pricesIncludeTax: true,
      );
      expect(t.discount, 11.400);
      expect(t.tax, 12.600); // 102.6 − 90
      expect(t.grandTotal, 102.600);
    });

    test('مستندٌ بلا أسطر إجمالياتُه صفر', () {
      final t = SalesDocumentTotals.compute(const []);
      expect(t.grandTotal, 0);
      expect(t.lineCount, 0);
    });
  });

  group('طلب البيع', () {
    test('نوع الطلب مشتقٌّ من رابط العرض', () {
      final direct = _order([_l(1, 1)]);
      expect(direct.orderType, SalesOrderType.direct);
      final fromQuote = SalesOrderDraft(
        orderDate: DateTime(2026, 11, 15),
        sourceQuotationId: 9,
        lines: const [],
      );
      expect(fromQuote.orderType, SalesOrderType.fromQuotation);
      // النسخُ يحفظ الرابط ولا يمكن مسحُه من copyWith.
      expect(fromQuote.copyWith(notes: 'x').orderType,
          SalesOrderType.fromQuotation);
    });

    test('الإجماليات من الرأس بإعداد الشمول', () {
      final o = _order([_l(10, 11.4, tax: 14)], inclusive: true);
      expect(o.totals.grandTotal, 114.000);
    });

    test('التحقق: عميل ومستودع وأسطر', () {
      final empty = _order(const [], customer: null, warehouse: null);
      expect(empty.validate(), containsAll([
        SalesDocumentIssue.missingCustomer,
        SalesDocumentIssue.missingWarehouse,
        SalesDocumentIssue.noLines,
      ]));
      expect(_order([_l(1, 5)]).isValid, isTrue);
    });

    test('التحقق: كمية وسعر وخصم وسعر صرف ومرجع وموعد وشروط', () {
      final bad = _order([_l(0, -1, disc: 120)]).copyWith(
        exchangeRate: 0,
        customerRef: 'x' * 101,
        expectedDate: DateTime(2026, 11, 1),
        deliveryTerms: 'bogus',
        paymentMethod: 'barter',
      );
      expect(bad.validate(), containsAll([
        SalesDocumentIssue.invalidQuantity,
        SalesDocumentIssue.negativePrice,
        SalesDocumentIssue.invalidDiscount,
        SalesDocumentIssue.invalidExchangeRate,
        SalesDocumentIssue.customerRefTooLong,
        SalesDocumentIssue.expectedBeforeDate,
        SalesDocumentIssue.unknownDeliveryTerms,
        SalesDocumentIssue.unknownPaymentMethod,
      ]));
    });

    test('التحويل إلى فاتورة: من «معتمد» فقط (قرار المالك س-3)', () {
      final o = _order([_l(1, 1)]);
      expect(o.canConvertToInvoice, isFalse);
      expect(o.copyWith(status: 'confirmed').canConvertToInvoice, isTrue);
      expect(o.copyWith(status: 'cancelled').canConvertToInvoice, isFalse);
      expect(o.copyWith(status: 'delivered').canConvertToInvoice, isFalse);
      expect(o.isEditable, isTrue);
      expect(o.copyWith(status: 'confirmed').isEditable, isFalse);
    });
  });

  group('عرض السعر', () {
    QuotationDraft quote({
      bool inclusive = false,
      DateTime? validity,
      String status = QuotationStatus.draft,
      List<SalesDocumentLine>? lines,
    }) =>
        QuotationDraft(
          quotationDate: DateTime(2026, 11, 15),
          validityDate: validity ?? DateTime(2026, 11, 30),
          pricesIncludeTax: inclusive,
          customerId: 3,
          warehouseId: 2,
          status: status,
          lines: lines ?? [_l(1, 100, tax: 16)],
        );

    test('لقطة الضريبة تبقى كما أُنشئت ولا يغيّرها copyWith', () {
      final q = quote(inclusive: true);
      expect(q.copyWith(notes: 'ملاحظة').pricesIncludeTax, isTrue);
      expect(q.copyWith(status: QuotationStatus.approved).pricesIncludeTax,
          isTrue);
      // شاملٌ: ١٠٠ شاملة ⇒ الإجمالي ١٠٠ لا ١١٦.
      expect(q.totals.grandTotal, 100.000);
      expect(quote().totals.grandTotal, 116.000);
    });

    test('الصلاحية: اليوم الأخير صالح وبعده منتهٍ', () {
      final q = quote(validity: DateTime(2026, 11, 30));
      expect(q.isExpiredAt(DateTime(2026, 11, 30, 23, 59)), isFalse);
      expect(q.isExpiredAt(DateTime(2026, 12, 1)), isTrue);
    });

    test('التحويل إلى طلب: من معتمد، مرة واحدة وليس بعد الانتهاء', () {
      final now = DateTime(2026, 11, 20);
      expect(quote().canConvertToSalesOrder(now), isFalse);
      expect(quote(status: QuotationStatus.approved).canConvertToSalesOrder(now),
          isTrue);
      expect(
          quote(status: QuotationStatus.convertedToOrder)
              .canConvertToSalesOrder(now),
          isFalse);
      expect(
          quote(status: QuotationStatus.approved)
              .canConvertToSalesOrder(DateTime(2027, 1, 1)),
          isFalse,
          reason: 'انتهت الصلاحية 11-30');
      final linked = QuotationDraft(
        quotationDate: DateTime(2026, 11, 15),
        pricesIncludeTax: false,
        convertedToSalesOrderId: 5,
      );
      expect(linked.canConvertToSalesOrder(now), isFalse);
      expect(linked.isEditable, isFalse);
    });

    test('النسخ: صفٌّ جديد بلا رقم ولا روابط، ولقطةٌ جديدة للضريبة', () {
      final q = QuotationDraft(
        id: 4,
        quotationNumber: 'QUOT-0001586',
        quotationDate: DateTime(2026, 11, 15),
        pricesIncludeTax: false,
        status: QuotationStatus.convertedToOrder,
        convertedToSalesOrderId: 8,
        customerId: 3,
        warehouseId: 2,
        lines: [_l(2, 10)],
      );
      final c = q.copyForNew(
        today: DateTime(2026, 12, 2),
        currentPricesIncludeTax: true,
      );
      expect(c.id, isNull);
      expect(c.quotationNumber, isNull);
      expect(c.status, QuotationStatus.draft);
      expect(c.convertedToSalesOrderId, isNull);
      expect(c.pricesIncludeTax, isTrue);
      expect(c.quotationDate, DateTime(2026, 12, 2));
      expect(c.lines, hasLength(1));
    });

    test('التحقق: عميل ومستودع وأسطر وصلاحية قبل التاريخ', () {
      final bad = QuotationDraft(
        quotationDate: DateTime(2026, 11, 15),
        pricesIncludeTax: false,
        validityDate: DateTime(2026, 11, 1),
      );
      expect(bad.validate(), containsAll([
        SalesDocumentIssue.missingCustomer,
        SalesDocumentIssue.missingWarehouse,
        SalesDocumentIssue.noLines,
        SalesDocumentIssue.validityBeforeDate,
      ]));
      expect(quote().isValid, isTrue);
    });
  });
}
