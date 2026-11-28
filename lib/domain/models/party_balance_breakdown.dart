// الأرقامُ الثلاثة لرصيد الطرف (الرصيد · منها غير محصَّل · المتاح للاسترداد)
// ومجموعةُ حالات الورقة الواردة «غير المحصَّلة» — دالّةٌ نقيّةٌ بلا تبعيّات.
//
// ⚠️ **قراءةٌ فقط.** لا شيءَ هنا يغيّر رصيداً ولا قيداً ولا ورقة: الشيكُ يُخفض
// الرصيدَ والسقفَ **عند الاستلام** (`commercial_papers_dao.dart` →
// `_cpApplyBalanceSideEffects` حالة `pending`: `adjustPartyBalance(−amount)`)،
// وهذه الأرقامُ **بيانٌ** لا تخصمُ غيرَ المحصَّل مرّةً ثانيةً من الرصيد
// (قرارُ الشركة و-5، والمالك 2026-11-27).
//
// ═══ اصطلاحُ الإشارة ═══
// `parties.balance`: **موجبٌ = مدينٌ على الطرف، سالبٌ = دائنٌ له** (استلامُ
// قبضٍ/شيكٍ ينقص الرصيدَ: `adjustPartyBalance(partyId, -amount)`).
//
// ═══ قراراتُ المالك المحسومة ═══
// ١) المتاحُ للاستخدام = الرصيدُ الدائنُ كلُّه (لا يُطرح منه غيرُ المحصَّل).
// ٢) المتاحُ للاسترداد = max(0، الدائن − غير المحصَّل).
// ٣) الشيكُ المظهَّر (endorsed) غيرُ محصَّلٍ حتى تأكيدٍ يدويٍّ لاحق.

/// حالاتُ ورقة القبض (`direction = 'received'`) التي تُعدّ **غيرَ محصَّلة**.
///
/// المصدرُ — `commercial_papers_dao.dart` (خريطةُ الانتقالات `:206-216`،
/// وآثارُ الرصيد/الخزنة `_cpApplyBalanceSideEffects`):
///
/// | الحالة | حالُ المال | غيرُ محصَّلة؟ |
/// |---|---|---|
/// | `pending` | بيدنا، لم تُودَع | نعم |
/// | `in_portfolio` | في الحافظة (تنظيميّ) | نعم |
/// | `deposited` · `deposited_for_collection` | عند البنك برسم التحصيل | نعم |
/// | `endorsed` | خرجت إلى طرفٍ ثالث؛ **لا انتقالَ يؤكّد صرفَها** وقد ترتدّ (`endorsed→bounced`) | نعم (القرار 5) |
/// | `partially_cashed` | مذكورةٌ في تعليق العمود وتسمية الواجهة ولا يكتبها أيُّ كودٍ اليوم؛ ما بقي فيها لم يُحصَّل | نعم (احتياطاً) |
/// | `cashed` · `collected` | حُصِّلت (خزنةٌ/بنك) | لا |
/// | `bounced` | ارتدّت — الدينُ عاد إلى الرصيد | لا |
/// | `cancelled` · `returned` | خرجت من التداول | لا |
///
/// `partial_collected` ليست حالةً: سطرُ تاريخٍ في `paper_status_history`
/// (من التحصيل الجزئي القديم المحذوف بقرار المحاسب 2026-11-28 م3؛ تبقى الصفوف
/// القديمة للعرض التاريخي ولا حالةَ جديدة بهذا الاسم).
const Set<String> kUncollectedChequeStatuses = {
  'pending',
  'in_portfolio',
  'deposited',
  'deposited_for_collection',
  'endorsed',
  'partially_cashed',
};

/// هل [status] حالةُ ورقةٍ واردةٍ غيرِ محصَّلة؟
bool isUncollectedChequeStatus(String status) =>
    kUncollectedChequeStatuses.contains(status);

/// الأرقامُ الثلاثةُ (وما يشتقُّ منها). كلُّها بثلاث خانات (JOD).
class PartyBalanceBreakdown {
  const PartyBalanceBreakdown({
    required this.balance,
    required this.credit,
    required this.uncollected,
    required this.uncollectedCount,
    required this.availableForUse,
    required this.availableForRefund,
  });

  /// الرصيدُ كما هو (يشمل الشيكات منذ الاستلام). سالبٌ = دائن.
  final double balance;

  /// الجزءُ الدائنُ من الرصيد: `max(0, −balance)`.
  final double credit;

  /// مجموعُ مبالغ الأوراق غير المحصَّلة (بيانٌ — لا يُخصم من الرصيد).
  final double uncollected;

  /// عددُ الأوراق غير المحصَّلة.
  final int uncollectedCount;

  /// المتاحُ للاستخدام (شراءٌ على الرصيد): الدائنُ كلُّه.
  final double availableForUse;

  /// المتاحُ للاسترداد نقداً: `max(0, credit − uncollected)`.
  final double availableForRefund;
}

int _toMilli(double v) => (v * 1000).round();
double _fromMilli(int m) => m / 1000;

/// يحسب [PartyBalanceBreakdown] من [balance] (إشارةُ `parties.balance`) ومبالغِ
/// الأوراق الواردة غير المحصَّلة [uncollectedAmounts].
///
/// الحسابُ بأعدادٍ صحيحةٍ من الألف (ثلاث خانات) فلا يتراكم خطأُ الفاصلة
/// العائمة (`0.1 + 0.2`).
PartyBalanceBreakdown partyBalanceBreakdown({
  required double balance,
  required Iterable<double> uncollectedAmounts,
}) {
  final balanceM = _toMilli(balance);
  final creditM = balanceM < 0 ? -balanceM : 0;
  var uncollectedM = 0;
  var count = 0;
  for (final a in uncollectedAmounts) {
    uncollectedM += _toMilli(a);
    count++;
  }
  final refundM = creditM - uncollectedM;
  return PartyBalanceBreakdown(
    balance: _fromMilli(balanceM),
    credit: _fromMilli(creditM),
    uncollected: _fromMilli(uncollectedM),
    uncollectedCount: count,
    availableForUse: _fromMilli(creditM),
    availableForRefund: _fromMilli(refundM > 0 ? refundM : 0),
  );
}
