// هل حفظُ تعديلِ فاتورةِ مشترياتٍ يغيّر شيئاً مالياً أو مخزونياً؟
//
// السطرُ مخزَّنٌ بتكلفةِ وحدةٍ صافيةٍ دقيقة (وفي الفواتير الأقدم مقرَّبةٍ لثلاث
// منازل)، وبصافيه داخل إجماليّه. فالشاشةُ تبني سعرَها من الصافي
// ([storedPurchaseLineNet]) وتعرض ما خُزِّن: 10000 × 0.0124 تُعرَض 124.000 لا
// 120.000، وكتابةُ 0.012 تعديلٌ. والخادمُ يستقبل التكلفةَ كما عُرضت بلا إجماليِّ
// سطر، فلا يُميَّز فيها ردُّ المخزَّن من سعرٍ مقصود: تُعَدّ ردّاً، ويقول الجوابُ إنّ
// شيئاً لم يتغيّر ([repeatsPurchaseCost]).
import '../../core/constants/app_constants.dart';
import '../../core/i18n/tr.dart';
import '../../core/utils/financial_utils.dart';
import 'purchase_line_discount.dart';

/// ما فعله حفظُ تعديلِ فاتورةِ مشتريات.
enum PurchaseEditOutcome {
  /// لا شيءَ كُتب: المبالغُ والبنودُ والنصوصُ كما هي مخزَّنة.
  unchanged,

  /// كُتبت الملاحظاتُ أو رقمُ فاتورة المورد وحدَهما، ولم تتحرّك المبالغ.
  textOnly,

  /// عُكست الفاتورةُ وأُعيد ترحيلُها.
  reposted,
}

/// رفضُ تعديلٍ لا تسعه مبالغُ سُدِّدت بسندٍ أو شيكٍ وُزِّع على الفاتورة.
class PurchaseEditBlockedException implements Exception {
  PurchaseEditBlockedException.supplier(double allocated)
      : message = tr(
          'لا يمكن تغيير مورد الفاتورة: سُدِّد منها {p0} بسند أو شيك باسم موردها الحالي.',
          {'p0': allocated.toStringAsFixed(AppConstants.decimalPlaces)},
        );

  PurchaseEditBlockedException.amount(double allocated)
      : message = tr(
          'لا يمكن حفظ التعديل: سُدِّد من الفاتورة {p0} بسند أو شيك، فلا يقل إجماليها ولا المدفوع عن ذلك. لتخفيض قيمتها سجّل مرتجع مشتريات.',
          {'p0': allocated.toStringAsFixed(AppConstants.decimalPlaces)},
        );

  final String message;

  @override
  String toString() => message;
}

/// رمزُ رفضِ تعديل فاتورة شراءٍ عليها مرتجعٌ قائم أو إلغائها. يصنّفه الصندوقُ
/// الصادر رفضاً نهائيّاً، فلا يُقرأ 409 «موجودٌ سلفاً».
const kPurchaseHasReturnCode = 'PURCHASE_HAS_RETURN';

/// رفضُ تعديل فاتورة شراءٍ أو إلغائها أو حذفها وعليها مرتجعٌ قائم: كلٌّ منها
/// يعكس كمّيّةَ الفاتورة كلَّها، والمرتجَعُ منها خرج من قبل.
class PurchaseHasReturnException implements Exception {
  PurchaseHasReturnException()
      : message = tr(
          'على هذه الفاتورة مرتجع مشتريات قائم، فلا تُعدَّل ولا تُلغى ولا تُحذف. ألغِ المرتجع أولاً من شاشة «مرتجع المشتريات» ثم أعد المحاولة.',
        );

  final String message;

  @override
  String toString() => message;
}

/// هل [sent] هي التكلفةُ [stored] نفسُها، أو هي كما تُعرَض مقرَّبةً؟ المخزَّنةُ
/// دقيقةٌ (10 ÷ 3) والمعروضةُ 3.333: ردُّها ليس تغييراً، و3.334 تغيير.
bool repeatsPurchaseCost(double sent, double stored) =>
    (sent - stored).abs() <= 0.000001 ||
    (sent - FinancialUtils.round(stored)).abs() <= 0.000001;

/// سطرُ فاتورةِ مشترياتٍ للمقارنة — مخزَّناً أو وارداً. الكمّيّةُ والتكلفةُ
/// بوحدة الأساس. [taxAmount] بـ`null` ⇒ لم يُرسَل مبلغ.
class PurchaseEditLine {
  const PurchaseEditLine({
    required this.productId,
    required this.quantity,
    required this.unitCost,
    this.total,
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

  /// صافي السطر + ضريبتُه كما خُزِّنا. وفي السطر الوارد: `null` ⇒ لم يُرسِل
  /// المنادي إجماليَّ السطر (مسارُ الخادم).
  final double? total;
  final double discount;
  final double taxRate;
  final double? taxAmount;
  final String? unitName;
  final double quantityInBase;
  final String? batchNumber;
  final DateTime? expiryDate;
}

/// صافي سطرٍ مخزَّن قبل الضريبة، بدقّته: من إجماليّه لا من تكلفة وحدته المقرَّبة.
///
/// والصفُّ الذي لا يتّفق إجماليُّه مع تكلفة وحدته إلّا بأكثرَ من تقريبها (كتبته
/// نسخةٌ أقدمُ على قاعدةٍ أخرى) يُقرأ من التكلفة كما كان.
double storedPurchaseLineNet({
  required double quantity,
  required double unitCost,
  required double total,
  required double taxAmount,
}) {
  final byUnit = quantity * unitCost;
  final net = FinancialUtils.round(total - taxAmount);
  final roundingRoom = FinancialUtils.halfMinorUnit * (quantity.abs() + 1);
  return (net - byUnit).abs() <= roundingRoom + 1e-9 ? net : byUnit;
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

  final storedNets = [
    for (final l in stored)
      storedPurchaseLineNet(
        quantity: l.quantity,
        unitCost: l.unitCost,
        total: l.total ?? 0,
        taxAmount: l.taxAmount ?? 0,
      ),
  ];
  List<double> grossOf(List<double> nets) => resolvePurchaseLineGross(
        netPerLine: nets,
        explicitDiscountPerLine: [for (final l in stored) l.discount],
        documentDiscount: storedDiscount,
      );
  final screenGross = grossOf(storedNets);
  final echoedGross =
      grossOf([for (final l in stored) l.quantity * l.unitCost]);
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
        storedNet: storedNets[s],
        storedScreenGross: screenGross[s],
        storedEchoedGross: echoedGross[s],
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
  required double storedNet,
  required double storedScreenGross,
  required double storedEchoedGross,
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
  // الخادمُ يملأ نسبةَ الصنف على سطرٍ معفىً لم يُرسَل إجماليُّه: نسبةٌ بلا ضريبةٍ
  // في الطرفين ليست تغييراً من العميل.
  final rateFilledByServer =
      requested.total == null && storedTax == 0 && requestedTax == 0;
  if (!_near(stored.taxRate, requested.taxRate) && !rateFilledByServer) {
    return false;
  }
  if (stored.taxRate > 0) {
    if ((storedTax > 0) != (requestedTax > 0)) return false;
  } else if (requestedTax > 0 &&
      FinancialUtils.round(requestedTax) != FinancialUtils.round(storedTax)) {
    return false;
  }

  final screenUnitCost =
      stored.quantity > 0 ? storedScreenGross / stored.quantity : 0.0;
  if (_near(requested.unitCost, screenUnitCost)) return true;
  final net = FinancialUtils.round(requestedNet);
  if (net == FinancialUtils.round(storedNet)) return true;
  if (requested.total != null) return false;
  final echoedUnitCost =
      stored.quantity > 0 ? storedEchoedGross / stored.quantity : 0.0;
  return _near(requested.unitCost, echoedUnitCost) ||
      _near(requested.unitCost, FinancialUtils.round(echoedUnitCost)) ||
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
