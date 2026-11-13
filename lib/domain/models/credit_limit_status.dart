// حالةُ الحدّ الائتمانيّ لطرفٍ — بنفس دلالات `credit_limit_guard.dart`:
//   • الحدُّ 0 (أو أقلّ) ⇒ **بلا حدّ** (غيرُ مضبوط)؛
//   • التعرّضُ = رصيدُ الطرف الحاليّ + الجزءُ **الآجل** من العملية؛
//   • التجاوزُ ⇒ التعرّضُ > الحدّ (بهامش 0.005 كما في الحارس)؛
//   • «قريب» ⇒ التعرّضُ ≥ 80% من الحدّ دون تجاوز.
// نقيٌّ: لا واجهةَ ولا قاعدة.

enum CreditLimitLevel { unlimited, within, near, exceeded }

class CreditLimitStatus {
  const CreditLimitStatus({
    required this.limit,
    required this.balance,
    required this.pendingCredit,
    required this.level,
  });

  /// عتبةُ «قريب من الحدّ».
  static const double nearRatio = 0.8;

  factory CreditLimitStatus.compute({
    required double limit,
    required double balance,
    double pendingCredit = 0,
  }) {
    final exposure = balance + (pendingCredit < 0 ? 0 : pendingCredit);
    final CreditLimitLevel level;
    if (limit <= 0) {
      level = CreditLimitLevel.unlimited;
    } else if (exposure > limit + 0.005) {
      level = CreditLimitLevel.exceeded;
    } else if (exposure >= limit * nearRatio) {
      level = CreditLimitLevel.near;
    } else {
      level = CreditLimitLevel.within;
    }
    return CreditLimitStatus(
      limit: limit,
      balance: balance,
      pendingCredit: pendingCredit,
      level: level,
    );
  }

  final double limit;
  final double balance;
  final double pendingCredit;
  final CreditLimitLevel level;

  bool get isUnlimited => level == CreditLimitLevel.unlimited;
  double get exposure => balance + (pendingCredit < 0 ? 0 : pendingCredit);

  /// المتاحُ = الحدُّ − التعرّض (سالبٌ عند التجاوز). `null` عند «بلا حدّ».
  double? get available => isUnlimited ? null : limit - exposure;
}
