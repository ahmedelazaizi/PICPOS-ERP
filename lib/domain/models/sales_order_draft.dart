// مسوّدةُ طلب البيع (ص٦ من تصميم الشركة) — نموذجٌ **نقيٌّ** بلا واجهةٍ ولا قاعدة.
//
// الأعمدةُ هنا هي ما تستهلكه واجهةُ طلب البيع من وثيقة المخطط 201 (القسم 3)،
// ولا يُحفَظ شيءٌ منها بعد (الربطُ في S6C.2). والحسابُ يمرّ بالدالة المشتركة
// [SalesDocumentTotals] (= `FinancialUtils.calculateInvoiceTotals`).
import 'sales_document_line.dart';
import 'sales_order_display_status.dart';
import 'sales_order_flow.dart';

/// شروطُ التسليم — رمزٌ من قائمةٍ ثابتةٍ في الكود (بلا CHECK في القاعدة).
class SalesOrderDeliveryTerms {
  const SalesOrderDeliveryTerms._();
  static const warehousePickup = 'warehouse_pickup';
  static const deliverToCustomer = 'deliver_to_customer';
  static const all = [warehousePickup, deliverToCustomer];
}

/// طرقُ الدفع كما في الفاتورة. الفراغُ (`null`) = غيرُ محدَّد.
const List<String> kSalesOrderPaymentMethods = ['cash', 'credit', 'bank', 'click'];

/// «نوع الطلب» — **بلا عمود**: مشتقٌّ من رابط العرض (قرار المالك).
enum SalesOrderType { direct, fromQuotation }

/// رأسُ المسوّدة وأسطرُها.
class SalesOrderDraft {
  const SalesOrderDraft({
    required this.orderDate,
    this.id,
    this.orderNumber,
    this.customerId,
    this.warehouseId,
    this.branchId,
    this.userId,
    this.repEmployeeId,
    this.paymentMethod,
    this.currencyId,
    this.exchangeRate,
    this.priceListId,
    this.deliveryAddress = '',
    this.deliveryTerms,
    this.customerRef = '',
    this.expectedDate,
    this.notes = '',
    this.status = 'draft',
    this.sourceQuotationId,
    this.convertedToInvoiceId,
    this.sourceQuotationNumber,
    this.convertedToInvoiceNumber,
    this.cancelReason,
    this.pricesIncludeTax = false,
    this.lines = const [],
  });

  final int? id;

  /// يُولَّد عند الحفظ (`SO-` بعرض 5)؛ فارغٌ في المسودة الجديدة.
  final String? orderNumber;
  final DateTime orderDate;
  final int? customerId;
  final int? warehouseId;

  /// لقطةٌ من `warehouses.branch_id` عند الإنشاء.
  final int? branchId;
  final int? userId;
  final int? repEmployeeId;
  final String? paymentMethod;
  final int? currencyId;
  final double? exchangeRate;
  final int? priceListId;
  final String deliveryAddress;
  final String? deliveryTerms;
  final String customerRef;
  final DateTime? expectedDate;
  final String notes;

  /// الحالةُ المخزَّنة (draft/sent/confirmed/delivered/cancelled).
  final String status;

  /// رابطُ عرض السعر الذي نشأ منه الطلب — مصدرُ «نوع الطلب».
  final int? sourceQuotationId;
  final int? convertedToInvoiceId;

  /// أرقامُ العرض فقط (يملؤها المستودع عند التحميل): رقمُ عرض المصدر، ورقمُ
  /// الفاتورة الناتجة. لا أعمدةَ لها.
  final String? sourceQuotationNumber;
  final String? convertedToInvoiceNumber;

  /// سببُ الإلغاء للعرض فقط: يُسجَّل في سجلّ النشاط لا في عمود (قرار س-1).
  final String? cancelReason;

  /// إعدادُ النظام وقتَ الإنشاء (لا يُعدَّل لكل طلب).
  final bool pricesIncludeTax;
  final List<SalesDocumentLine> lines;

  SalesOrderType get orderType => sourceQuotationId == null
      ? SalesOrderType.direct
      : SalesOrderType.fromQuotation;

  SalesOrderStage get stage => salesOrderStageOf(status);

  /// يُحرَّر ما دام مسودةً (والمؤكَّدُ يُحرَّر بعد «إرجاعه إلى مسودة»).
  bool get isEditable => stage == SalesOrderStage.draft;

  /// التحويلُ من «معتمد» فقط (قرار المالك س-3).
  ///
  /// P3-ج2: المفوترُ جزئياً (`invoiced_qty` على بعض الأسطر) يبقى `confirmed`
  /// ويقبل تحويلَ المتبقّي؛ أما بلا أسطرٍ محمَّلة فالشرطُ القديم (لا فاتورة بعد).
  bool get canConvertToInvoice =>
      stage == SalesOrderStage.confirmed &&
      (convertedToInvoiceId == null ||
          (isPartiallyInvoiced && lines.any((l) => l.remainingQty > 0)));

  /// P3-ج3: هل فُوتر بعضُ أي سطر (`invoiced_qty` > 0)؟ — لتسمية العرض.
  SalesOrderDisplayStatus get displayStatus => salesOrderDisplayStatus(
      status, lines.any((l) => l.convertedQty > 1e-9));

  /// «محوَّل جزئياً»: مشتقٌّ من `invoiced_qty` لا حالةٌ مخزَّنة.
  bool get isPartiallyInvoiced =>
      stage == SalesOrderStage.confirmed &&
      lines.any((l) => l.convertedQty > 1e-9) &&
      lines.any((l) => l.remainingQty > 0);

  /// زرُّ «تحويل جزئي»: طلبٌ معتمدٌ له سطرٌ بمتبقٍّ ومعرّفٍ محفوظ.
  bool get canConvertPartially =>
      canConvertToInvoice &&
      lines.any((l) => l.lineId != null && l.remainingQty > 0);

  /// موانعُ إجراءٍ: المسودةُ تقبل بلا أسطر ولا طريقة دفع، والاعتمادُ يشترط الكلّ.
  List<SalesDocumentIssue> issuesFor({required bool approve}) => [
        for (final i in validate(approve: approve))
          if (approve || i != SalesDocumentIssue.noLines) i,
      ];

  SalesDocumentTotals get totals => SalesDocumentTotals.compute(
        lines,
        pricesIncludeTax: pricesIncludeTax,
      );

  /// موانعُ الاعتماد/الحفظ؛ فارغةٌ = صالحة.
  List<SalesDocumentIssue> validate({bool approve = false}) {
    final out = <SalesDocumentIssue>[];
    if (customerId == null) out.add(SalesDocumentIssue.missingCustomer);
    if (warehouseId == null) out.add(SalesDocumentIssue.missingWarehouse);
    out.addAll(validateSalesDocumentLines(lines));
    final rate = exchangeRate;
    if (rate != null && (rate.isNaN || rate <= 0)) {
      out.add(SalesDocumentIssue.invalidExchangeRate);
    }
    if (customerRef.trim().length > 100) {
      out.add(SalesDocumentIssue.customerRefTooLong);
    }
    final due = expectedDate;
    if (due != null && _day(due).isBefore(_day(orderDate))) {
      out.add(SalesDocumentIssue.expectedBeforeDate);
    }
    final terms = deliveryTerms;
    if (terms != null && !SalesOrderDeliveryTerms.all.contains(terms)) {
      out.add(SalesDocumentIssue.unknownDeliveryTerms);
    }
    final pay = paymentMethod;
    if (pay == null) {
      if (approve) out.add(SalesDocumentIssue.missingPaymentMethod);
    } else if (!kSalesOrderPaymentMethods.contains(pay)) {
      out.add(SalesDocumentIssue.unknownPaymentMethod);
    }
    return out;
  }

  bool get isValid => validate().isEmpty;

  /// عند **إنشاء** طلبٍ جديد فقط: اللقطةُ من إعداد النظام الحاليّ.
  SalesOrderDraft withNewTaxSnapshot(bool systemSetting) {
    if (id != null || systemSetting == pricesIncludeTax) return this;
    return SalesOrderDraft(
      orderDate: orderDate,
      orderNumber: orderNumber,
      customerId: customerId,
      warehouseId: warehouseId,
      branchId: branchId,
      userId: userId,
      repEmployeeId: repEmployeeId,
      paymentMethod: paymentMethod,
      currencyId: currencyId,
      exchangeRate: exchangeRate,
      priceListId: priceListId,
      deliveryAddress: deliveryAddress,
      deliveryTerms: deliveryTerms,
      customerRef: customerRef,
      expectedDate: expectedDate,
      notes: notes,
      status: status,
      sourceQuotationId: sourceQuotationId,
      convertedToInvoiceId: convertedToInvoiceId,
      sourceQuotationNumber: sourceQuotationNumber,
      convertedToInvoiceNumber: convertedToInvoiceNumber,
      cancelReason: cancelReason,
      pricesIncludeTax: systemSetting,
      lines: lines,
    );
  }

  SalesOrderDraft copyWith({
    int? id,
    String? orderNumber,
    int? convertedToInvoiceId,
    String? convertedToInvoiceNumber,
    String? cancelReason,
    int? customerId,
    int? warehouseId,
    int? branchId,
    int? repEmployeeId,
    String? paymentMethod,
    int? currencyId,
    double? exchangeRate,
    int? priceListId,
    String? deliveryAddress,
    String? deliveryTerms,
    String? customerRef,
    DateTime? orderDate,
    DateTime? expectedDate,
    String? notes,
    String? status,
    List<SalesDocumentLine>? lines,
  }) =>
      SalesOrderDraft(
        id: id ?? this.id,
        orderNumber: orderNumber ?? this.orderNumber,
        orderDate: orderDate ?? this.orderDate,
        customerId: customerId ?? this.customerId,
        warehouseId: warehouseId ?? this.warehouseId,
        branchId: branchId ?? this.branchId,
        userId: userId,
        repEmployeeId: repEmployeeId ?? this.repEmployeeId,
        paymentMethod: paymentMethod ?? this.paymentMethod,
        currencyId: currencyId ?? this.currencyId,
        exchangeRate: exchangeRate ?? this.exchangeRate,
        priceListId: priceListId ?? this.priceListId,
        deliveryAddress: deliveryAddress ?? this.deliveryAddress,
        deliveryTerms: deliveryTerms ?? this.deliveryTerms,
        customerRef: customerRef ?? this.customerRef,
        expectedDate: expectedDate ?? this.expectedDate,
        notes: notes ?? this.notes,
        status: status ?? this.status,
        sourceQuotationId: sourceQuotationId,
        convertedToInvoiceId:
            convertedToInvoiceId ?? this.convertedToInvoiceId,
        sourceQuotationNumber: sourceQuotationNumber,
        convertedToInvoiceNumber:
            convertedToInvoiceNumber ?? this.convertedToInvoiceNumber,
        cancelReason: cancelReason ?? this.cancelReason,
        pricesIncludeTax: pricesIncludeTax,
        lines: lines ?? this.lines,
      );

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
}
