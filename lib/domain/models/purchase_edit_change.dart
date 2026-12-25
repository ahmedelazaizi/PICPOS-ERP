// هل حفظُ تعديلِ فاتورةِ مشترياتٍ يغيّر شيئاً مالياً أو مخزونياً؟
//
// المقارنةُ ليست «الواردُ = المخزَّن» حرفاً: السطرُ مخزَّنٌ بتكلفةِ وحدةٍ صافيةٍ
// مقرَّبةٍ لثلاث منازل، والشاشةُ تبني منها سعراً إجمالياً
// ([resolvePurchaseLineGross]). فسطرٌ قيمتُه 10.000 لثلاث وحداتٍ يعود من شاشةٍ
// لم يلمسها أحدٌ 9.999، ومعه إجماليُّ الفاتورة والمدفوعُ المحصورُ به. فالواردُ
// يُقارَن بما ترسله الشاشةُ لفاتورةٍ لم تُمَسّ، وبالمخزَّن نفسِه (مسارُ الخادم).
import '../../core/utils/financial_utils.dart';
import 'purchase_line_discount.dart';

/// سطرُ فاتورةِ مشترياتٍ للمقارنة — مخزَّناً أو وارداً. الكمّيّةُ والتكلفةُ
/// بوحدة الأساس. [taxAmount] بـ`null` ⇒ لم يُرسَل مبلغ.
class PurchaseEditLine {
  const PurchaseEditLine({
    required this.productId,
    required this.quantity,
    required this.unitCost,
    this.total = 0,
    this.discount = 0,
    this.taxRate = 0,
    this.taxAmount,
    this.unitName,
    this.quantityInBase = 1,
    this.batchNumber,
    this.expiryDate,
  });

  final int productId;
  final double quantity;
  final double unitCost;

  /// صافي السطر + ضريبتُه كما خُزِّنا. لا يُقرأ من السطر الوارد.
  final double total;
  final double discount;
  final double taxRate;
  final double? taxAmount;
  final String? unitName;
  final double quantityInBase;
  final String? batchNumber;
  final DateTime? expiryDate;
}

/// `true` ⇒ السطورُ والخصمُ والضريبةُ والمدفوعُ كما هي مخزَّنة.
bool isPurchaseEditUnchanged({
  required List<PurchaseEditLine> stored,
  required List<PurchaseEditLine> requested,
  required double storedDiscount,
  required double requestedDiscount,
  required double storedTotal,
  required double storedPaid,
  required double requestedPaid,
}) {
  if (stored.length != requested.length) return false;

  final requestedExplicit = [for (final l in requested) l.discount];
  // قاعدةُ المحرّك: خصمُ المستند لا يقلّ عن مجموع خصوم السطور.
  final explicitSum = FinancialUtils.round(
    requestedExplicit.fold<double>(0, (a, d) => d > 0 ? a + d : a),
  );
  final requestedDocument = FinancialUtils.round(requestedDiscount);
  final effectiveDiscount =
      requestedDocument > explicitSum ? requestedDocument : explicitSum;
  if (effectiveDiscount != FinancialUtils.round(storedDiscount)) return false;

  final screenGross = resolvePurchaseLineGross(
    netPerLine: [for (final l in stored) l.quantity * l.unitCost],
    explicitDiscountPerLine: [for (final l in stored) l.discount],
    documentDiscount: storedDiscount,
  );
  final requestedGross = [for (final l in requested) l.quantity * l.unitCost];
  final requestedNets = resolvePurchaseLineNets(
    grossPerLine: requestedGross,
    explicitDiscountPerLine: requestedExplicit,
    documentDiscount: effectiveDiscount,
  );
  final requestedTaxes = resolvePurchaseLineTaxes(
    lineNets: requestedNets,
    taxRates: [for (final l in requested) l.taxRate],
    suppliedTaxAmounts: [for (final l in requested) l.taxAmount],
  );

  // بلا اعتمادٍ على الترتيب: استعلاما الشاشة والمحرّك بلا `ORDER BY`.
  final unmatched = [for (var i = 0; i < stored.length; i++) i];
  for (var r = 0; r < requested.length; r++) {
    final match = unmatched.indexWhere(
      (s) => _sameLine(
        stored: stored[s],
        storedScreenGross: screenGross[s],
        requested: requested[r],
        requestedNet: requestedNets[r],
        requestedTax: requestedTaxes[r],
      ),
    );
    if (match < 0) return false;
    unmatched.removeAt(match);
  }

  final requestedTotal = FinancialUtils.round(
    FinancialUtils.round(
          requestedGross.fold<double>(0, (a, v) => a + v) - effectiveDiscount,
        ) +
        FinancialUtils.round(requestedTaxes.fold<double>(0, (a, v) => a + v)),
  );
  return _samePaid(
    storedPaid: FinancialUtils.round(storedPaid),
    storedTotal: FinancialUtils.round(storedTotal),
    requestedPaid: FinancialUtils.round(requestedPaid),
    requestedTotal: requestedTotal,
  );
}

bool _sameLine({
  required PurchaseEditLine stored,
  required double storedScreenGross,
  required PurchaseEditLine requested,
  required double requestedNet,
  required double requestedTax,
}) {
  if (stored.productId != requested.productId ||
      !_near(stored.quantity, requested.quantity) ||
      FinancialUtils.round(stored.discount) !=
          FinancialUtils.round(requested.discount) ||
      _text(stored.batchNumber) != _text(requested.batchNumber) ||
      !_sameMoment(stored.expiryDate, requested.expiryDate)) {
    return false;
  }
  // الشاشةُ لا تحمل معاملَ الوحدة (ترسل 1) وتكتب «قطعة» لسطرٍ بلا وحدة، والكمّيّةُ
  // بالأساس متساويةٌ أصلاً — فلا يُحسَب أيٌّ منهما تغييراً.
  if (!_near(requested.quantityInBase, 1) &&
      !_near(requested.quantityInBase, stored.quantityInBase)) {
    return false;
  }
  final storedUnit = _text(stored.unitName);
  final requestedUnit = _text(requested.unitName);
  if (storedUnit != null &&
      requestedUnit != null &&
      storedUnit != requestedUnit) {
    return false;
  }

  final storedTax = stored.taxAmount ?? 0;
  if (!_near(stored.taxRate, requested.taxRate)) return false;
  if (stored.taxRate > 0) {
    if ((storedTax > 0) != (requestedTax > 0)) return false;
  } else if (requestedTax > 0 &&
      FinancialUtils.round(requestedTax) != FinancialUtils.round(storedTax)) {
    return false;
  }

  final screenUnitCost =
      stored.quantity > 0 ? storedScreenGross / stored.quantity : 0.0;
  if (_near(requested.unitCost, screenUnitCost) ||
      _near(requested.unitCost, FinancialUtils.round(screenUnitCost))) {
    return true;
  }
  final net = FinancialUtils.round(requestedNet);
  return net == FinancialUtils.round(stored.total - storedTax) ||
      net == FinancialUtils.round(stored.quantity * stored.unitCost);
}

/// المدفوعُ نفسُه، أو المدفوعُ محصوراً بإجماليٍّ أنقصه تقريبُ إعادةِ الحساب وحدَه.
/// والمدفوعُ الزائدُ على إجماليِّه المخزَّن لا يدخل هنا: ردُّه إلى الإجماليّ
/// تصحيحٌ حقيقيّ.
bool _samePaid({
  required double storedPaid,
  required double storedTotal,
  required double requestedPaid,
  required double requestedTotal,
}) =>
    requestedPaid == storedPaid ||
    (storedPaid <= storedTotal &&
        requestedPaid == requestedTotal &&
        requestedTotal < storedPaid);

bool _near(double a, double b) => (a - b).abs() < 1e-9;

String? _text(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

bool _sameMoment(DateTime? a, DateTime? b) =>
    a == null || b == null ? a == b : a.isAtSameMomentAs(b);
