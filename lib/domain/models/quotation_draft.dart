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
  final List<SalesDocumentLine> lines;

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
  bool canConvertToSalesOrder(DateTime now) => _open && !isExpiredAt(now);

  /// زرُّ «تحويل إلى فاتورة» (التحويلُ القائم): من عرضٍ مفتوح غير منتهٍ.
  bool canConvertToInvoice(DateTime now) => _open && !isExpiredAt(now);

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
    return out;
  }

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
      lines: lines,
    );
  }

  QuotationDraft copyWith({
    int? id,
    String? quotationNumber,
    int? convertedToSalesOrderId,
    int? convertedToInvoiceId,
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
        lines: lines ?? this.lines,
      );
}
