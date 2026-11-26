// سطرُ وإجمالياتُ مستندَي «طلب البيع» و«عرض السعر» — **حسابٌ خالصٌ**.
//
// مشتركٌ بين `sales_order_draft.dart` و`quotation_draft.dart` كي لا تُكتَب
// المعادلةُ مرتين. ولا يخترع معادلة: الخصمُ قبل الضريبة وثلاثُ خاناتِ JOD
// عبر [FinancialUtils.calculateInvoiceTotals] وحدَها (قرارُ المالك).
import '../../core/utils/financial_utils.dart';
import 'line_discount.dart';

/// سطرُ مستندٍ بيعيّ: الصنفُ بوحدتِه (`unit_name`) وكميّتُه بالوحدة
/// و`quantity_in_base` (= الكمية × معامل الوحدة) كما في وثيقة المخطط 201.
class SalesDocumentLine {
  const SalesDocumentLine({
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.unitPrice,
    this.unitName = 'قطعة',
    this.unitFactor = 1,
    this.discountPercent = 0,
    this.taxRate = 0,
    this.taxExempt = false,
    this.sku = '',
    this.lineId,
    this.convertedQty = 0,
  });

  /// معرّفُ السطر المحفوظ (sales_order_items.id / quotation_items.id) — للتحويل الجزئي.
  final int? lineId;

  /// الكميةُ المحوَّلة (invoiced_qty للطلب، converted_qty للعرض) — P3-ج2.
  final double convertedQty;

  /// المتبقّي = الكمية − المحوَّل (لا يقلّ عن صفر).
  double get remainingQty {
    final r = quantity - convertedQty;
    return r <= 1e-9 ? 0.0 : r;
  }

  final int productId;
  final String productName;
  final String sku;

  /// الكميةُ بوحدة السطر (قد تكون كسريّة: ٠٫٢٥٠).
  final double quantity;
  final String unitName;

  /// عددُ الوحدات الأساس في الوحدة الواحدة.
  final double unitFactor;
  final double unitPrice;

  /// خصمُ السطر نسبةً (٠–١٠٠)؛ والمبلغُ مشتقٌّ منها كالفاتورة.
  final double discountPercent;
  final double taxRate;

  /// صنفٌ معفى: يُضرَب بصفرٍ مهما كانت نسبتُه المخزَّنة.
  final bool taxExempt;

  double get effectiveTaxRate => taxExempt ? 0.0 : taxRate;

  /// `quantity_in_base` — الكميةُ بالوحدة الأساس (بلا ضجيج الفاصلة العائمة).
  double get quantityInBase =>
      (quantity * unitFactor * 1000000).roundToDouble() / 1000000;

  /// الكميةُ × السعر قبل الخصم والضريبة.
  double get grossSubtotal =>
      FinancialUtils.calculateLineSubtotal(quantity, unitPrice);

  double get _pct => discountPercent.isNaN
      ? 0.0
      : discountPercent < 0
          ? 0.0
          : (discountPercent > 100 ? 100.0 : discountPercent);

  /// مبلغُ الخصم المشتقُّ من النسبة (مقصوصٌ على قيمة السطر).
  double get discountAmount => lineDiscountAmountFromPercent(
        lineSubtotal: grossSubtotal,
        percent: _pct,
      );

  /// هل المُدخَلُ صالح: كميةٌ موجبة وسعرٌ غير سالب ونسبةٌ ضمن [0, 100].
  bool get hasValidQuantity => quantity > 0 && unitFactor > 0;
  bool get hasValidPrice => unitPrice >= 0;
  bool get hasValidDiscount =>
      !discountPercent.isNaN && discountPercent >= 0 && discountPercent <= 100;

  /// خصمٌ **بالقيمة**: يُحوَّل إلى النسبة بلا تقريب (كالفاتورة). القيمةُ غير
  /// الصالحة (سالبة/أكبرُ من السطر) تُبقي النسبةَ السابقةَ فيردّ `null`.
  SalesDocumentLine? withDiscountAmount(double amount) {
    final r = lineDiscountPercentFromAmount(
        lineSubtotal: grossSubtotal, amount: amount);
    if (!r.isOk) return null;
    return copyWith(discountPercent: r.percent);
  }

  SalesDocumentLine copyWith({
    double? quantity,
    double? unitPrice,
    double? discountPercent,
    String? unitName,
    double? unitFactor,
    double? convertedQty,
  }) =>
      SalesDocumentLine(
        productId: productId,
        productName: productName,
        sku: sku,
        quantity: quantity ?? this.quantity,
        unitPrice: unitPrice ?? this.unitPrice,
        unitName: unitName ?? this.unitName,
        unitFactor: unitFactor ?? this.unitFactor,
        discountPercent: discountPercent ?? this.discountPercent,
        taxRate: taxRate,
        taxExempt: taxExempt,
        lineId: lineId,
        convertedQty: convertedQty ?? this.convertedQty,
      );
}

/// إجمالياتُ المستند — تُشتقّ من الأسطر ولا تُخزَّن.
class SalesDocumentTotals {
  const SalesDocumentTotals({
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.grandTotal,
    required this.lineTotals,
    required this.lineTaxes,
    required this.lineCount,
    required this.quantityTotal,
  });

  /// مجموعُ الأسطر قبل الخصم والضريبة (الإجمالي الخام).
  final double subtotal;
  final double discount;
  final double tax;
  final double grandTotal;

  /// إجماليُّ كلّ سطرٍ بعد خصمِه وشاملاً ضريبتَه — ما يُعرَض في عمود «الإجمالي».
  final List<double> lineTotals;
  final List<double> lineTaxes;
  final int lineCount;
  final double quantityTotal;

  static const empty = SalesDocumentTotals(
    subtotal: 0,
    discount: 0,
    tax: 0,
    grandTotal: 0,
    lineTotals: [],
    lineTaxes: [],
    lineCount: 0,
    quantityTotal: 0,
  );

  /// الحسابُ الوحيد: [FinancialUtils.calculateInvoiceTotals] بخصوم الأسطر.
  /// مع [pricesIncludeTax] يُعدّ السعرُ شاملاً للضريبة فتُستخرَج منه.
  factory SalesDocumentTotals.compute(
    List<SalesDocumentLine> lines, {
    bool pricesIncludeTax = false,
  }) {
    if (lines.isEmpty) return empty;
    final e = FinancialUtils.calculateInvoiceTotals(
      items: [
        for (final l in lines)
          (
            quantity: l.quantity,
            unitPrice: l.unitPrice,
            taxRatePercent: l.effectiveTaxRate,
          ),
      ],
      lineDiscountAmounts: [for (final l in lines) l.discountAmount],
      pricesIncludeTax: pricesIncludeTax,
    );
    return SalesDocumentTotals(
      subtotal: e.subtotal,
      discount: e.totalDiscount,
      tax: e.totalTax,
      grandTotal: e.grandTotal,
      lineTotals: [
        for (var i = 0; i < lines.length; i++)
          FinancialUtils.round(e.lineNets[i] + e.lineTaxes[i]),
      ],
      lineTaxes: e.lineTaxes,
      lineCount: lines.length,
      quantityTotal: lines.fold<double>(0, (s, l) => s + l.quantity),
    );
  }
}

/// أسبابُ منع الحفظ المشتركة — رموزٌ لا نصوص (الواجهةُ تترجمها).
enum SalesDocumentIssue {
  missingCustomer,
  missingWarehouse,
  noLines,
  invalidQuantity,
  negativePrice,
  invalidDiscount,
  invalidExchangeRate,
  customerRefTooLong,
  expectedBeforeDate,
  validityBeforeDate,
  unknownDeliveryTerms,
  unknownPaymentMethod,

  /// طريقةُ الدفع شرطُ **اعتمادٍ** لطلب البيع لا شرطُ مسودة.
  missingPaymentMethod,
}

/// فحصُ الأسطر المشترك.
List<SalesDocumentIssue> validateSalesDocumentLines(
  List<SalesDocumentLine> lines,
) {
  final out = <SalesDocumentIssue>[];
  if (lines.isEmpty) out.add(SalesDocumentIssue.noLines);
  if (lines.any((l) => !l.hasValidQuantity)) {
    out.add(SalesDocumentIssue.invalidQuantity);
  }
  if (lines.any((l) => !l.hasValidPrice)) {
    out.add(SalesDocumentIssue.negativePrice);
  }
  if (lines.any((l) => !l.hasValidDiscount)) {
    out.add(SalesDocumentIssue.invalidDiscount);
  }
  return out;
}
