import 'financial_utils.dart';

class PaymentDistribution {
  final double cash;
  final double bank;
  final double click;

  const PaymentDistribution({this.cash = 0, this.bank = 0, this.click = 0});
}

class PaymentDiff {
  final double cashDiff;
  final double bankDiff;
  final double clickDiff;
  final PaymentDistribution newDistribution;

  const PaymentDiff({
    required this.cashDiff,
    required this.bankDiff,
    required this.clickDiff,
    required this.newDistribution,
  });
}

class SalesPaymentCalculator {
  static String getSafeType(String paymentMethod) {
    if (paymentMethod == 'multiple' || paymentMethod == 'mixed') return 'multiple';
    if (paymentMethod == 'click') return 'click';
    if (paymentMethod == 'transfer' || paymentMethod == 'card' || paymentMethod == 'bank') return 'bank';
    return 'cash';
  }

  static PaymentDistribution extractOldDistribution({
    required String paymentMethod,
    required double totalPaid,
    required double cashPaid,
    required double bankPaid,
    required double clickPaid,
  }) {
    final safeType = getSafeType(paymentMethod);
    if (safeType == 'multiple') {
      return PaymentDistribution(cash: cashPaid, bank: bankPaid, click: clickPaid);
    } else if (safeType == 'click') {
      return PaymentDistribution(click: totalPaid);
    } else if (safeType == 'bank') {
      return PaymentDistribution(bank: totalPaid);
    } else {
      return PaymentDistribution(cash: totalPaid);
    }
  }

  /// Calculates new distribution proportionally based on changes to total payment
  static PaymentDiff computeProportionalDiff({
    required String oldPaymentMethod,
    required double oldTotalPaid,
    required double oldCashPaid,
    required double oldBankPaid,
    required double oldClickPaid,
    required String newPaymentMethod,
    required double newTotalPaid,
  }) {
    final oldDist = extractOldDistribution(
      paymentMethod: oldPaymentMethod,
      totalPaid: oldTotalPaid,
      cashPaid: oldCashPaid,
      bankPaid: oldBankPaid,
      clickPaid: oldClickPaid,
    );

    double newCash = 0, newBank = 0, newClick = 0;

    if (getSafeType(newPaymentMethod) == 'multiple') {
      final cashRatio = oldTotalPaid > 0 ? (oldDist.cash / oldTotalPaid) : 0.5;
      final clickRatio = oldTotalPaid > 0 ? (oldDist.click / oldTotalPaid) : 0.0;
      newCash = newTotalPaid * cashRatio;
      newClick = newTotalPaid * clickRatio;
      newBank = newTotalPaid - newCash - newClick;
    } else if (getSafeType(newPaymentMethod) == 'click') {
      newClick = newTotalPaid;
    } else if (getSafeType(newPaymentMethod) == 'bank') {
      newBank = newTotalPaid;
    } else {
      newCash = newTotalPaid;
    }

    final newDist = PaymentDistribution(cash: newCash, bank: newBank, click: newClick);

    return PaymentDiff(
      cashDiff: newCash - oldDist.cash,
      bankDiff: newBank - oldDist.bank,
      clickDiff: newClick - oldDist.click,
      newDistribution: newDist,
    );
  }

  /// Calculates new distribution when only payment methods change
  static PaymentDiff computeMethodChangeDiff({
    required String oldPaymentMethod,
    required double totalPaid,
    required double oldCashPaid,
    required double oldBankPaid,
    required double oldClickPaid,
    required String newPaymentMethod,
    double? explicitlyProvidedNewCash,
    double? explicitlyProvidedNewBank,
  }) {
    final oldDist = extractOldDistribution(
      paymentMethod: oldPaymentMethod,
      totalPaid: totalPaid,
      cashPaid: oldCashPaid,
      bankPaid: oldBankPaid,
      clickPaid: oldClickPaid,
    );
    
    double newCash = 0, newBank = 0, newClick = 0;

    if (getSafeType(newPaymentMethod) == 'multiple') {
      newCash = explicitlyProvidedNewCash ?? 0;
      newBank = explicitlyProvidedNewBank ?? (totalPaid - newCash);
    } else if (getSafeType(newPaymentMethod) == 'click') {
      newClick = totalPaid;
    } else if (getSafeType(newPaymentMethod) == 'cash') {
      newCash = totalPaid;
    } else {
      newBank = totalPaid;
    }

    final newDist = PaymentDistribution(cash: newCash, bank: newBank, click: newClick);

    return PaymentDiff(
      cashDiff: newCash - oldDist.cash,
      bankDiff: newBank - oldDist.bank,
      clickDiff: newClick - oldDist.click,
      newDistribution: newDist,
    );
  }
}

/// ما يدخل الفاتورةَ فعلاً من المدفوع (ح-5 (ج-2)).
///
/// الفاتورةُ لا تستوعب أكثرَ من `total - roundingAdjustment`. وما زاد على ذلك
/// في **النقد** فكّةٌ تُردّ للعميل: لا تدخل الدرجَ ولا الأستاذَ ولا رصيدَ
/// الطرف (الإنشاءُ لا يكتب رصيداً دائناً للعميل — `remaining > 0` فقط)، فلا
/// قيدَ لها. بلا هذا كان `paid` الأكبرُ من الإجماليّ يُنتج قيداً مدينُه
/// `paid` ودائنُه `total`، وكان التسامحُ القديمُ يحجز الفرقَ صامتاً على
/// `rounding_difference`؛ وهذا ما مُنع.
///
/// نقطةٌ واحدةٌ يمرّ بها الإنشاءُ (الأوركستريتر والـDAO) وتعديلُ الفاتورة.
/// لا تمسّ إلا فائضَ **النقد**: ما زاد في البنك/كليك أو في غير النقد ليس
/// فكّةً، فيبقى كما هو ويرفضه الموازِنُ بصوتٍ عالٍ كما كان.
class SaleTender {
  const SaleTender({
    required this.paid,
    required this.cashAmount,
    required this.changeDue,
  });

  /// المدفوعُ المقبول على الفاتورة.
  final double paid;

  /// حصّةُ النقد في الدفع المقسَّم بعد ردّ الفكّة (`null` إن لم يُمرَّر).
  final double? cashAmount;

  /// الفكّةُ المردودة (≥ 0).
  final double changeDue;
}

SaleTender settleSaleTender({
  required double total,
  required double paid,
  double roundingAdjustment = 0,
  required String paymentMethod,
  double? cashAmount,
}) {
  final ceilingMinor =
      FinancialUtils.toMinorUnits(total - roundingAdjustment);
  final excessMinor = FinancialUtils.toMinorUnits(paid) - ceilingMinor;
  SaleTender unchanged() =>
      SaleTender(paid: paid, cashAmount: cashAmount, changeDue: 0);
  if (excessMinor <= 0) return unchanged();

  final int cutMinor;
  switch (paymentMethod) {
    // `credit` مع مدفوعٍ يفوق الإجماليّ يُرحَّل نقداً (classifySettlement ⇒ cash).
    case 'cash' || 'credit':
      cutMinor = excessMinor;
    case 'multiple' || 'mixed':
      final cashMinor = FinancialUtils.toMinorUnits(cashAmount ?? 0);
      cutMinor = excessMinor < cashMinor ? excessMinor : cashMinor;
    default:
      return unchanged();
  }
  if (cutMinor <= 0) return unchanged();
  final cut = FinancialUtils.fromMinorUnits(cutMinor);
  return SaleTender(
    paid: FinancialUtils.round(paid - cut),
    cashAmount: cashAmount == null
        ? null
        : FinancialUtils.round(cashAmount > cut ? cashAmount - cut : 0),
    changeDue: cut,
  );
}
