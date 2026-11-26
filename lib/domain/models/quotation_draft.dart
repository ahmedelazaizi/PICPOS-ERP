// مسوّدةُ عرض السعر الكامل (ص٨ من تصميم الشركة) — نموذجٌ **نقيٌّ**.
//
// الأعمدةُ هي ما تستهلكه واجهةُ العرض من وثيقة المخطط 201 (القسم 4). والحسابُ
// عبر [SalesDocumentTotals] (= `FinancialUtils.calculateInvoiceTotals`).
//
// 🔴 قرارُ المالك: مربعُ «الأسعار تشمل ضريبة المبيعات» **لقطةٌ** من إعداد
// النظام تُثبَّت عند الإنشاء ولا تُعدَّل لكل عرض؛ فهو يأتي من المُنشئ لا من
// مُدخَل المستخدم، ولا يوجد له محوِّلٌ في [QuotationDraft.copyWith].
import 'sales_document_line.dart';

/// حالاتُ العرض. المخزَّنُ اليوم draft/converted؛ والباقي نصٌّ بلا CHECK.
class QuotationStatus {
  const QuotationStatus._();
  static const draft = 'draft';
  static const approved = 'approved';
  static const convertedToOrder = 'converted_to_order';
  static const converted = 'converted';

  /// ملغى — قيمةٌ نصيّةٌ لا عمود (بلا CHECK)؛ والسببُ في سجلّ النشاط.
  static const cancelled = 'cancelled';
}

class QuotationDraft {
  const QuotationDraft({
    required this.quotationDate,
    required this.pricesIncludeTax,
    this.id,
    this.quotationNumber,
    this.customerId,
    this.warehouseId,
    this.branchId,
    this.userId,
    this.currencyId,
    this.exchangeRate,
    this.validityDate,
    this.pricesValidUntilExpiry = true,
    this.notes = '',
    this.status = QuotationStatus.draft,
    this.convertedToSalesOrderId,
    this.convertedToInvoiceId,
    this.repEmployeeId,
    this.customerRef = '',
    this.convertedToSalesOrderNumber,
    this.convertedToInvoiceNumber,
    this.cancelReason,
    this.followupStatus,
    this.lines = const [],
  });

  final int? id;

  /// بادئةٌ من الإعدادات (`QUOT`)؛ تُولَّد عند الحفظ.
  final String? quotationNumber;
  final DateTime quotationDate;
  final int? customerId;
  final int? warehouseId;
  final int? branchId;
  final int? userId;
  final int? currencyId;
  final double? exchangeRate;

  /// «صالح حتى».
  final DateTime? validityDate;

  /// مربعُ «الأسعار سارية حتى تاريخ الانتهاء» (افتراضيّه مفعَّل).
  final bool pricesValidUntilExpiry;

  /// لقطةُ إعداد النظام `prices_include_tax` — للقراءة فقط.
  final bool pricesIncludeTax;
  final String notes;
  final String status;
  final int? convertedToSalesOrderId;
  final int? convertedToInvoiceId;

  /// «مندوب المبيعات» (قرار المالك 2026-11-23): العمودُ `quotations.rep_employee_id`
  /// بلا FK، ويُنقل إلى الطلب عند التحويل.
  final int? repEmployeeId;

  /// «مرجع العميل» (≤ 100): العمودُ `quotations.customer_ref`، ويُنقل إلى الطلب.
  final String customerRef;

  /// أرقامُ المستندات الناتجة للعرض فقط (يملؤها المستودع) — لا أعمدةَ لها.
  final String? convertedToSalesOrderNumber;
  final String? convertedToInvoiceNumber;

  /// سببُ الإلغاء للعرض فقط: يُسجَّل في سجلّ النشاط (قرار س-1).
  final String? cancelReason;

  /// المتابعةُ التجاريّة (و-6): sent/accepted/rejected أو null (بلا متابعة).
  /// **منفصلةٌ عن [status]** ولا تُشترط للتحويل (ans.txt:268).
  final String? followupStatus;
  final List<SalesDocumentLine> lines;

  /// «محوَّل جزئياً»: مشتقٌّ من converted_qty (يبقى معتمداً حتى تُغطّى كلُّ الأسطر).
  bool get isPartiallyConverted =>
      status == QuotationStatus.approved &&
      lines.any((l) => l.convertedQty > 1e-9) &&
      lines.any((l) => l.remainingQty > 0);

  /// زرُّ «تحويل جزئي إلى طلب»: معتمدٌ غيرُ منتهٍ وله سطرٌ بمتبقٍّ ومعرّفٍ محفوظ.
  bool canConvertPartiallyToOrder(DateTime now) =>
      canConvertToSalesOrder(now) &&
      lines.any((l) => l.lineId != null && l.remainingQty > 0);

  bool get isCancelled => status == QuotationStatus.cancelled;

  SalesDocumentTotals get totals => SalesDocumentTotals.compute(
        lines,
        pricesIncludeTax: pricesIncludeTax,
      );

  /// انتهت صلاحيةُ العرض في اليوم [now]؟ (اليومُ الأخيرُ ما زال صالحاً.)
  bool isExpiredAt(DateTime now) {
    final v = validityDate;
    if (v == null) return false;
    return DateTime(now.year, now.month, now.day)
        .isAfter(DateTime(v.year, v.month, v.day));
  }

  bool get _open =>
      convertedToSalesOrderId == null &&
      convertedToInvoiceId == null &&
      (status == QuotationStatus.draft || status == QuotationStatus.approved);

  /// يُحرَّر ما دام مسودةً أو معتمداً غيرَ محوَّل.
  bool get isEditable => _open;

  /// زرُّ «تحويل إلى طلب بيع»: مرةً واحدة (يمنع التكرار)، ولا بعد الانتهاء.
  /// التحويلُ من «معتمد» فقط (قرار المالك س-3).
  bool canConvertToSalesOrder(DateTime now) =>
      _open && status == QuotationStatus.approved && !isExpiredAt(now);

  /// زرُّ «تحويل إلى فاتورة» (التحويلُ القائم): من عرضٍ مفتوح غير منتهٍ.
  bool canConvertToInvoice(DateTime now) =>
      _open && status == QuotationStatus.approved && !isExpiredAt(now);

  List<SalesDocumentIssue> validate() {
    final out = <SalesDocumentIssue>[];
    if (customerId == null) out.add(SalesDocumentIssue.missingCustomer);
    if (warehouseId == null) out.add(SalesDocumentIssue.missingWarehouse);
    out.addAll(validateSalesDocumentLines(lines));
    final rate = exchangeRate;
    if (rate != null && (rate.isNaN || rate <= 0)) {
      out.add(SalesDocumentIssue.invalidExchangeRate);
    }
    final v = validityDate;
    if (v != null &&
        DateTime(v.year, v.month, v.day).isBefore(
            DateTime(quotationDate.year, quotationDate.month,
                quotationDate.day))) {
      out.add(SalesDocumentIssue.validityBeforeDate);
    }
    if (customerRef.trim().length > 100) {
      out.add(SalesDocumentIssue.customerRefTooLong);
    }
    return out;
  }

  /// موانعُ إجراء: المسودةُ تقبل بلا أسطر، والاعتمادُ يشترط الكلّ.
  List<SalesDocumentIssue> issuesFor({required bool approve}) => [
        for (final i in validate())
          if (approve || i != SalesDocumentIssue.noLines) i,
      ];

  bool get isValid => validate().isEmpty;

  /// نسخُ العرض: **صفٌّ جديد** برقمٍ جديد (فلا `id` ولا رقم) ومسودةٌ بلا روابط
  /// تحويل، وتُحفَظ لقطةُ الضريبة الحاليةُ من إعداد النظام [currentPricesIncludeTax].
  QuotationDraft copyForNew({
    required DateTime today,
    required bool currentPricesIncludeTax,
  }) =>
      QuotationDraft(
        quotationDate: today,
        pricesIncludeTax: currentPricesIncludeTax,
        customerId: customerId,
        warehouseId: warehouseId,
        branchId: branchId,
        userId: userId,
        currencyId: currencyId,
        exchangeRate: exchangeRate,
        validityDate: validityDate,
        pricesValidUntilExpiry: pricesValidUntilExpiry,
        repEmployeeId: repEmployeeId,
        customerRef: customerRef,
        notes: notes,
        lines: lines,
      );

  /// عند **إنشاء** عرضٍ جديد فقط: يثبّت اللقطةَ من إعداد النظام الحاليّ.
  /// العرضُ المحفوظُ (`id != null`) يُرجَع كما هو — فاللقطةُ لا تتغيّر بتغيّر
  /// الإعداد لاحقاً ولا يعدّلها المستخدمُ لكل عرض.
  QuotationDraft withNewTaxSnapshot(bool systemSetting) {
    if (id != null || systemSetting == pricesIncludeTax) return this;
    return QuotationDraft(
      quotationDate: quotationDate,
      pricesIncludeTax: systemSetting,
      quotationNumber: quotationNumber,
      customerId: customerId,
      warehouseId: warehouseId,
      branchId: branchId,
      userId: userId,
      currencyId: currencyId,
      exchangeRate: exchangeRate,
      validityDate: validityDate,
      pricesValidUntilExpiry: pricesValidUntilExpiry,
      notes: notes,
      status: status,
      convertedToSalesOrderId: convertedToSalesOrderId,
      convertedToInvoiceId: convertedToInvoiceId,
      repEmployeeId: repEmployeeId,
      customerRef: customerRef,
      convertedToSalesOrderNumber: convertedToSalesOrderNumber,
      convertedToInvoiceNumber: convertedToInvoiceNumber,
      cancelReason: cancelReason,
      followupStatus: followupStatus,
      lines: lines,
    );
  }

  QuotationDraft copyWith({
    int? id,
    String? quotationNumber,
    int? convertedToSalesOrderId,
    int? convertedToInvoiceId,
    String? convertedToSalesOrderNumber,
    String? convertedToInvoiceNumber,
    String? cancelReason,
    String? followupStatus,
    int? repEmployeeId,
    String? customerRef,
    int? customerId,
    int? warehouseId,
    int? branchId,
    int? currencyId,
    double? exchangeRate,
    DateTime? quotationDate,
    DateTime? validityDate,
    bool? pricesValidUntilExpiry,
    String? notes,
    String? status,
    List<SalesDocumentLine>? lines,
  }) =>
      QuotationDraft(
        id: id ?? this.id,
        quotationNumber: quotationNumber ?? this.quotationNumber,
        quotationDate: quotationDate ?? this.quotationDate,
        customerId: customerId ?? this.customerId,
        warehouseId: warehouseId ?? this.warehouseId,
        branchId: branchId ?? this.branchId,
        userId: userId,
        currencyId: currencyId ?? this.currencyId,
        exchangeRate: exchangeRate ?? this.exchangeRate,
        validityDate: validityDate ?? this.validityDate,
        pricesValidUntilExpiry:
            pricesValidUntilExpiry ?? this.pricesValidUntilExpiry,
        pricesIncludeTax: pricesIncludeTax,
        notes: notes ?? this.notes,
        status: status ?? this.status,
        convertedToSalesOrderId:
            convertedToSalesOrderId ?? this.convertedToSalesOrderId,
        convertedToInvoiceId:
            convertedToInvoiceId ?? this.convertedToInvoiceId,
        repEmployeeId: repEmployeeId ?? this.repEmployeeId,
        customerRef: customerRef ?? this.customerRef,
        convertedToSalesOrderNumber:
            convertedToSalesOrderNumber ?? this.convertedToSalesOrderNumber,
        convertedToInvoiceNumber:
            convertedToInvoiceNumber ?? this.convertedToInvoiceNumber,
        cancelReason: cancelReason ?? this.cancelReason,
        followupStatus: followupStatus ?? this.followupStatus,
        lines: lines ?? this.lines,
      );
}
