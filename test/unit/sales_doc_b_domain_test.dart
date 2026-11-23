// B2/B3 على مستوى المسودات النقية: طريقة الدفع شرطُ اعتمادٍ لا شرطُ مسودة،
// التحويلُ من «معتمد» فقط (قرار المالك س-3)، حالةُ الإلغاء، ومندوبُ العرض
// ومرجعُ العميل (س-2) ونقلُهما عند النسخ. القيمُ محسوبةٌ يدوياً.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quotation_draft.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';

const _sugar = SalesDocumentLine(
  productId: 2,
  productName: 'سكر',
  quantity: 30,
  unitPrice: 10,
  discountPercent: 5,
  taxRate: 16,
);

SalesOrderDraft _order({
  String status = 'draft',
  int? invoice,
  String? payment,
  int? source,
}) =>
    SalesOrderDraft(
      orderDate: DateTime(2026, 11, 15),
      customerId: 7,
      warehouseId: 2,
      paymentMethod: payment,
      status: status,
      convertedToInvoiceId: invoice,
      sourceQuotationId: source,
      lines: const [_sugar],
    );

QuotationDraft _quote({
  String status = QuotationStatus.draft,
  DateTime? validity,
}) =>
    QuotationDraft(
      quotationDate: DateTime(2026, 11, 15),
      validityDate: validity,
      pricesIncludeTax: false,
      customerId: 3,
      warehouseId: 2,
      status: status,
      lines: const [_sugar],
    );

void main() {
  group('السطر والمجاميع (السكر 30×10 بخصم 5% وضريبة 16%)', () {
    test('330.600 في المسودتين', () {
      final o = _order(payment: 'cash');
      expect(o.totals.lineTotals, [330.600]);
      expect(_quote().totals.lineTotals, [330.600]);
      expect(o.totals.discount, 15.000);
      expect(o.totals.tax, 45.600);
    });

    test('خصم مبلغ 15.000 على سطر 300 ⇒ 5% والمبلغ نفسه', () {
      const raw = SalesDocumentLine(
          productId: 2,
          productName: 'سكر',
          quantity: 30,
          unitPrice: 10,
          taxRate: 16);
      final n = raw.withDiscountAmount(15)!;
      expect(n.discountPercent, closeTo(5, 1e-9));
      expect(SalesDocumentTotals.compute([n]).lineTotals, [330.600]);
      expect(raw.withDiscountAmount(300.01), isNull);
    });

    test('كمية كسرية 1.4 × 12.345 = 17.283', () {
      const l = SalesDocumentLine(
          productId: 1, productName: 'قماش', quantity: 1.4, unitPrice: 12.345);
      expect(l.grossSubtotal, 17.283);
      expect(SalesDocumentTotals.compute([l]).grandTotal, 17.283);
    });
  });

  group('طريقة الدفع شرطُ اعتماد', () {
    test('المسودة بلا طريقة دفع صالحة، والاعتماد يرفضها', () {
      final o = _order();
      expect(o.validate(), isNot(contains(SalesDocumentIssue.missingPaymentMethod)));
      expect(o.validate(approve: true),
          contains(SalesDocumentIssue.missingPaymentMethod));
      expect(o.issuesFor(approve: false), isEmpty);
      expect(o.issuesFor(approve: true),
          [SalesDocumentIssue.missingPaymentMethod]);
    });

    test('مع طريقة دفع يمرّ الاعتماد', () {
      expect(_order(payment: 'cash').issuesFor(approve: true), isEmpty);
      expect(
          _order(payment: 'barter').issuesFor(approve: true),
          contains(SalesDocumentIssue.unknownPaymentMethod));
    });

    test('المسودة بلا أسطر مسموحة، والاعتماد يرفضها', () {
      final o = SalesOrderDraft(
          orderDate: DateTime(2026, 11, 15),
          customerId: 7,
          warehouseId: 2,
          paymentMethod: 'cash');
      expect(o.issuesFor(approve: false), isEmpty);
      expect(o.issuesFor(approve: true), [SalesDocumentIssue.noLines]);
    });
  });

  group('التحويل من «معتمد» فقط (س-3)', () {
    test('طلب البيع', () {
      expect(_order().canConvertToInvoice, isFalse);
      expect(_order(status: 'confirmed').canConvertToInvoice, isTrue);
      expect(_order(status: 'confirmed', invoice: 5).canConvertToInvoice,
          isFalse);
      expect(_order(status: 'delivered').canConvertToInvoice, isFalse);
      expect(_order(status: 'cancelled').canConvertToInvoice, isFalse);
    });

    test('عرض السعر', () {
      final now = DateTime(2026, 11, 20);
      expect(_quote().canConvertToSalesOrder(now), isFalse);
      expect(_quote().canConvertToInvoice(now), isFalse);
      final ok = _quote(status: QuotationStatus.approved);
      expect(ok.canConvertToSalesOrder(now), isTrue);
      expect(ok.canConvertToInvoice(now), isTrue);
      expect(ok.canConvertToSalesOrder(DateTime(2027, 1, 1)), isTrue,
          reason: 'بلا تاريخ صلاحية');
      final expired = _quote(
          status: QuotationStatus.approved, validity: DateTime(2026, 11, 16));
      expect(expired.canConvertToSalesOrder(now), isFalse);
    });
  });

  group('الإلغاء', () {
    test('cancelled قيمةٌ لحالة العرض، وللقراءة فقط', () {
      expect(QuotationStatus.cancelled, 'cancelled');
      final q = _quote(status: QuotationStatus.cancelled);
      expect(q.isCancelled, isTrue);
      expect(q.isEditable, isFalse);
      expect(q.canConvertToSalesOrder(DateTime(2026, 11, 20)), isFalse);
    });

    test('سببُ الإلغاء للعرض فقط (يُسجَّل في سجل النشاط لا في عمود)', () {
      final q = _quote(status: QuotationStatus.cancelled)
          .copyWith(cancelReason: 'طلب العميل');
      expect(q.cancelReason, 'طلب العميل');
      final o = _order(status: 'cancelled').copyWith(cancelReason: 'تكرار');
      expect(o.cancelReason, 'تكرار');
      expect(o.isEditable, isFalse);
    });
  });

  group('مندوب العرض ومرجع العميل (س-2)', () {
    test('يُحفظان ويُنسخان ولا يُمسحان بـcopyWith آخر', () {
      final q = _quote().copyWith(repEmployeeId: 4, customerRef: 'PO-77');
      expect(q.copyWith(notes: 'x').repEmployeeId, 4);
      expect(q.copyWith(notes: 'x').customerRef, 'PO-77');
      final c = q.copyForNew(
          today: DateTime(2026, 12, 1), currentPricesIncludeTax: false);
      expect(c.repEmployeeId, 4);
      expect(c.customerRef, 'PO-77');
      expect(q.withNewTaxSnapshot(true).customerRef, 'PO-77');
    });

    test('مرجع العميل ≤ 100 حرف', () {
      final q = _quote().copyWith(customerRef: 'x' * 101);
      expect(q.validate(), contains(SalesDocumentIssue.customerRefTooLong));
      expect(_quote().copyWith(customerRef: 'x' * 100).validate(), isEmpty);
    });
  });

  group('مصدر الطلب والمستند الناتج', () {
    test('أرقامٌ للعرض فقط وتبقى عبر copyWith', () {
      final o = SalesOrderDraft(
        orderDate: DateTime(2026, 11, 15),
        sourceQuotationId: 12,
        sourceQuotationNumber: 'QUOT-0001586',
      ).copyWith(notes: 'x');
      expect(o.sourceQuotationNumber, 'QUOT-0001586');
      expect(o.orderType, SalesOrderType.fromQuotation);
      final q = _quote().copyWith(
        convertedToSalesOrderId: 77,
        convertedToSalesOrderNumber: 'SO-00077',
      );
      expect(q.convertedToSalesOrderNumber, 'SO-00077');
    });
  });
}
