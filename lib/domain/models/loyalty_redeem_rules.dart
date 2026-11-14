// قواعدُ استبدال نقاط الولاء — دوالُّ خالصة (بلا قاعدة بيانات ولا واجهة).
//
// قرارُ المحاسب المحلي: «النقاط بنفس نظام الخصم: خصمٌ على المبيعات إمّا برقمٍ
// أو بنسبة، ويكون قبل الضريبة». فاستبدالُ النقاط **خصمُ فاتورةٍ قبل الضريبة**
// يُنقص الوعاءَ الضريبيَّ، ويمرّ من مسار خصم الفاتورة نفسِه (نفسُ الحقول
// والإجماليّات والإيصال)؛ والفرقُ الوحيد محاسبيّ: مدينُه حسابُ التزام الولاء
// (`loyalty_liability`) لا «خصم المبيعات» (IFRS 15 — وفاءٌ بالتزام الأداء
// المؤجَّل عند الكسب).
//
// تُستعمل من: مُنسِّق البيع (التحقق)، DAO الولاء (التطبيق الذرّي)، محرّكَي
// القيود (فصل سطر الخصم)، شاشة POS (المعاينة) — فلا يختلف رقمٌ بين طبقتين.
import 'dart:math' as math;

import '../../core/constants/app_constants.dart';
import '../../core/i18n/tr.dart';
import '../../core/utils/financial_utils.dart';

/// مفتاحُ إعداد «أقصى نسبة من صافي الفاتورة يجوز سدادها بالنقاط» (جدول
/// الإعدادات — بلا تغيير مخطَّط). الافتراضيّ [kLoyaltyDefaultMaxRedeemPercent].
const String kLoyaltyMaxRedeemPercentKey = 'loyalty_max_redeem_percent';
const double kLoyaltyDefaultMaxRedeemPercent = 50;

/// نوعُ إدخال الكاشير: نقاطٌ، أو قيمةٌ بالعملة، أو نسبةٌ من صافي الفاتورة.
enum LoyaltyRedeemMode { points, value, percent }

/// ما أدخله الكاشير في «استخدام النقاط».
class LoyaltyRedeemSpec {
  const LoyaltyRedeemSpec(this.mode, this.amount);
  final LoyaltyRedeemMode mode;
  final double amount;
}

/// شروطُ البرنامج ورصيدُ العميل وقتَ الاستبدال.
class LoyaltyRedeemTerms {
  const LoyaltyRedeemTerms({
    required this.valuePerPoint,
    required this.minBalance,
    required this.maxPercent,
    required this.balance,
  });

  /// قيمةُ النقطة الواحدة بالعملة (`redemptionRate`).
  final double valuePerPoint;

  /// أقلُّ رصيدٍ يُسمح عنده بالاستبدال (`minRedeemPoints`).
  final int minBalance;

  /// أقصى نسبةٍ من صافي الفاتورة قبل الضريبة (0–100).
  final double maxPercent;
  final int balance;
}

/// قيمةُ الخصم المحسوبة وعددُ النقاط المستهلَكة.
class LoyaltyRedeemPlan {
  const LoyaltyRedeemPlan({required this.points, required this.value});
  final int points;
  final double value;
}

/// نتيجةُ [resolveLoyaltyRedeem]: خطةٌ أو رسالةُ رفضٍ عربيّةٌ تعرضها الواجهةُ.
class LoyaltyRedeemResult {
  const LoyaltyRedeemResult.ok(LoyaltyRedeemPlan this.plan, this.maxValue)
      : error = null;
  const LoyaltyRedeemResult.denied(String this.error, this.maxValue)
      : plan = null;
  final LoyaltyRedeemPlan? plan;
  final String? error;

  /// أقصى قيمةٍ يجوز خصمُها بالنقاط الآن (الأصغرُ من سقف النسبة وقيمة الرصيد).
  final double maxValue;
}

/// رسائلُ طبقة البيانات (تُترجَم هنا لأنّ ملفات `part` لا تستورد `tr`).
String loyaltyNeedsCustomerMessage() =>
    tr('استخدام النقاط يتطلب تحديد عميل مسجّل (وليس «عميل نقدي»).');
String loyaltyNoProgramMessage() =>
    tr('لا يوجد برنامج ولاء نشط لهذا العميل.');
String loyaltyOnlineOnlyMessage() => tr(
    'استبدال نقاط الولاء يتطلب اتصالاً بالخادم؛ الجهاز غير متصل الآن، فلا يمكن استخدام النقاط. أكمل البيع بدون نقاط أو أعد المحاولة عند عودة الاتصال.');

double _pow10() => math.pow(10, AppConstants.decimalPlaces).toDouble();

/// تقريبٌ **لأسفل** لمنازل العملة (فلا يُمنح العميلُ فلساً لم يدفع نقاطَه).
double floorMoney(double v) =>
    (v * _pow10() + 1e-9).floorToDouble() / _pow10();

/// النقاطُ اللازمةُ لقيمةٍ [value]: **تقريبٌ لأعلى** — لا قيمةَ مجانية.
int pointsForValue(double value, double valuePerPoint) {
  if (valuePerPoint <= 0) return 0;
  final raw = value / valuePerPoint;
  final nearest = raw.roundToDouble();
  if ((raw - nearest).abs() < 1e-7) return nearest.toInt();
  return raw.ceil();
}

/// يحوّل إدخالَ الكاشير إلى (نقاط، قيمة) ويتحقّق من كلّ القيود:
///  • الحدّ الأدنى للرصيد، • كفايةُ الرصيد، • السقفُ النسبيّ من الصافي،
///  • ولا تتجاوزُ القيمةُ الصافيَ قبل الضريبة.
///
/// [net] = صافي الفاتورة قبل الضريبة والتوصيل **بعد** أيّ خصمٍ يدويّ.
LoyaltyRedeemResult resolveLoyaltyRedeem({
  required LoyaltyRedeemSpec spec,
  required LoyaltyRedeemTerms terms,
  required double net,
}) {
  final vpp = terms.valuePerPoint;
  final pct = terms.maxPercent.clamp(0.0, 100.0).toDouble();
  final capValue = FinancialUtils.round(net > 0 ? net * pct / 100 : 0);
  final balanceValue = floorMoney(terms.balance * vpp);
  final maxValue = math.min(capValue, balanceValue);
  LoyaltyRedeemResult no(String m) => LoyaltyRedeemResult.denied(m, maxValue);

  if (vpp <= 0) {
    return no(tr('قيمة استبدال النقطة غير مضبوطة في برنامج الولاء.'));
  }
  if (net <= 0) return no(tr('لا يوجد صافٍ على الفاتورة لخصمه بالنقاط.'));
  if (terms.balance <= 0 || terms.balance < terms.minBalance) {
    return no(tr(
      'رصيد العميل {p0} نقطة أقلُّ من الحدّ الأدنى للاستبدال ({p1} نقطة).',
      {'p0': terms.balance, 'p1': terms.minBalance},
    ));
  }

  if (spec.mode == LoyaltyRedeemMode.percent && spec.amount > 100) {
    return no(tr('النسبة يجب ألا تتجاوز 100%.'));
  }
  late final int points;
  late final double value;
  switch (spec.mode) {
    case LoyaltyRedeemMode.points:
      points = spec.amount.floor();
      value = floorMoney(points * vpp);
    case LoyaltyRedeemMode.value:
      value = FinancialUtils.round(spec.amount);
      points = pointsForValue(value, vpp);
    case LoyaltyRedeemMode.percent:
      value = FinancialUtils.round(net * spec.amount / 100);
      points = pointsForValue(value, vpp);
  }
  if (points <= 0 || value <= 0) {
    return no(tr('أدخل نقاطاً أو قيمةً أو نسبةً أكبر من صفر.'));
  }
  if (points > terms.balance) {
    return no(tr(
      'رصيد العميل {p0} نقطة لا يكفي لاستبدال {p1} نقطة.',
      {'p0': terms.balance, 'p1': points},
    ));
  }
  if (value > net + 1e-9) {
    return no(tr('قيمة الخصم تتجاوز صافي الفاتورة قبل الضريبة.'));
  }
  if (value > capValue + 1e-9) {
    return no(tr(
      'يتجاوز الحدَّ الأقصى للاستبدال ({p0}% من صافي الفاتورة = {p1}).',
      {'p0': _trim(pct), 'p1': capValue.toStringAsFixed(AppConstants.decimalPlaces)},
    ));
  }
  return LoyaltyRedeemResult.ok(
      LoyaltyRedeemPlan(points: points, value: value), maxValue);
}

String _trim(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

// ─────────────────────────────────────────────────────────────────────────
// وسمُ القيمة في ملاحظة حركة الدفتر (بلا تغيير مخطَّط)
// ─────────────────────────────────────────────────────────────────────────

/// ملاحظةُ حركةٍ تحمل قيمتَها بالعملة بوسمٍ مقروءٍ آلياً `|v=20.000|` —
/// فقيمةُ الخصم لا تُشتقّ لاحقاً من `نقاط × قيمة النقطة` لأنّ البرنامج قد تتغيّر
/// قيمتُه، والنقاطُ تُقرَّب لأعلى فلا تساوي القيمةَ بالضبط.
String loyaltyNoteWithValue(String text, double value) =>
    '$text |v=${value.toStringAsFixed(AppConstants.decimalPlaces)}|';

/// القيمةُ الموسومةُ في [note] أو 0.
double loyaltyValueFromNote(String? note) {
  if (note == null) return 0;
  final m = RegExp(r'\|v=([0-9]+(?:\.[0-9]+)?)\|').firstMatch(note);
  return m == null ? 0 : (double.tryParse(m.group(1)!) ?? 0);
}

// ─────────────────────────────────────────────────────────────────────────
// فصلُ سطر الخصم في القيد
// ─────────────────────────────────────────────────────────────────────────

/// يقسم سطرَ الخصم المدين في قيد البيع: ما سُدِّد بالنقاط يُقيَّد على التزام
/// الولاء، والباقي (خصمٌ يدويّ) على «خصم المبيعات». المجموعُ ثابتٌ فيبقى
/// القيدُ متوازناً. المسارُان (المصنع المستقلّ و`autoPostCashSale/CreditSale`)
/// يستعملان هذه الدالةَ نفسَها فيتطابق سطراهما.
({double salesDiscount, double loyalty}) splitSalesDiscountLegs(
  double discountLeg,
  double loyaltyValue,
) {
  final loyalty = loyaltyValue <= 0
      ? 0.0
      : FinancialUtils.round(math.min(loyaltyValue, discountLeg));
  return (
    salesDiscount: FinancialUtils.round(discountLeg - loyalty),
    loyalty: loyalty,
  );
}

// ─────────────────────────────────────────────────────────────────────────
// المرتجع بعد الاستبدال (قرارُ المذكّرة 1-و)
// ─────────────────────────────────────────────────────────────────────────

/// حصّةُ مرتجعٍ من النقاط المصروفة على فاتورته.
///
/// القاعدة: **يُردّ المالُ بقدر ما دُفع مالاً فقط** (إجماليُّ المرتجع محسوبٌ
/// أصلاً على سعرٍ بعد خصم النقاط)، والجزءُ الذي موّلتْه النقاطُ **يعود نقاطاً**
/// إلى رصيد العميل بنسبة المرتجع ([returnAmount] ÷ [invoiceTotal])، لا نقداً.
/// المرتجعُ الكاملُ (أو الذي يبلغ إجماليَّ الفاتورة) يعيد كلَّ ما بقي. ولا
/// يتجاوز المجموعُ التراكميُّ ما صُرف أبداً.
({int points, double value}) loyaltyRedeemReturnShare({
  required int redeemedPoints,
  required double redeemedValue,
  required int returnedPoints,
  required double returnedValue,
  required double returnAmount,
  required double invoiceTotal,
}) {
  final remainingPts = redeemedPoints - returnedPoints;
  if (redeemedPoints <= 0 || remainingPts <= 0 || returnAmount <= 0.0) {
    return (points: 0, value: 0.0);
  }
  final remainingVal =
      math.max(0.0, FinancialUtils.round(redeemedValue - returnedValue));
  final full = invoiceTotal <= 0.01 || returnAmount >= invoiceTotal - 0.01;
  final ratio = invoiceTotal > 0.01 ? (returnAmount / invoiceTotal) : 1.0;
  var pts = full
      ? remainingPts
      : (redeemedPoints * ratio.clamp(0.0, 1.0)).round();
  if (pts > remainingPts) pts = remainingPts;
  if (pts <= 0) return (points: 0, value: 0.0);
  final value = pts == remainingPts
      ? remainingVal
      : math.min(
          remainingVal,
          FinancialUtils.round(redeemedValue * pts / redeemedPoints),
        );
  return (points: pts, value: value);
}
