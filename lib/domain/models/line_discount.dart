/// خصمُ السطر بالقيمة — تحويلٌ دقيقٌ إلى النسبة التي يخزّنها السطر.
///
/// السطرُ (`CartItemEntity`) يخزّن **نسبةً** فقط، والمبلغُ مشتقٌّ منها
/// (`round2(subtotal × pct / 100)`). فالقيمةُ تُحوَّل إلى نسبةٍ **بلا تقريب**
/// (دقّةُ double كاملة) فيعيد الاشتقاقُ المبلغَ نفسَه بالضبط بعد التقريب
/// إلى منزلتين — دون تغيير جداول القاعدة.
library;

import 'dart:math' as math;

import '../../core/utils/financial_utils.dart';
import '../../core/utils/number_utils.dart';

/// نتيجةُ التحقّق من خصمِ قيمة.
enum LineDiscountAmountError { negative, aboveLineTotal, zeroLineTotal }

class LineDiscountResult {
  const LineDiscountResult.ok(this.percent) : error = null;
  const LineDiscountResult.error(this.error) : percent = null;
  final double? percent;
  final LineDiscountAmountError? error;
  bool get isOk => error == null;
}

/// يحوّل [amount] إلى نسبةٍ على [lineSubtotal] (الكمية × السعر قبل الخصم).
/// يُرفض: سالبٌ، أو أكبرُ من إجمالي السطر، أو إجماليٌّ صفريٌّ مع مبلغٍ موجب.
LineDiscountResult lineDiscountPercentFromAmount({
  required double lineSubtotal,
  required double amount,
}) {
  if (amount.isNaN || amount < 0) {
    return const LineDiscountResult.error(LineDiscountAmountError.negative);
  }
  if (amount == 0) return const LineDiscountResult.ok(0);
  if (lineSubtotal <= 0) {
    return const LineDiscountResult.error(LineDiscountAmountError.zeroLineTotal);
  }
  // سماحٌ بنصف قرشٍ لضوضاء التقريب فقط.
  if (amount > lineSubtotal + 0.005) {
    return const LineDiscountResult.error(LineDiscountAmountError.aboveLineTotal);
  }
  return LineDiscountResult.ok(
      math.min(100.0, amount / lineSubtotal * 100.0));
}

/// المبلغُ الذي ستعرضه الفاتورةُ لنسبةٍ — نفسُ اشتقاق `CartItemEntity`.
double lineDiscountAmountFromPercent({
  required double lineSubtotal,
  required double percent,
}) =>
    NumberUtils.roundCurrency(lineSubtotal * (percent / 100));

/// نسبةُ [amount] من [lineSubtotal] للعرض (٠ حين لا إجماليّ).
double lineDiscountPercentOfAmount({
  required double lineSubtotal,
  required double amount,
}) =>
    lineSubtotal <= 0 || amount <= 0
        ? 0.0
        : math.min(100.0, amount / lineSubtotal * 100.0);

/// نسبةٌ مُدخلةٌ في نموذج فاتورةٍ **يخزّن المبلغَ** (المشتريات): تُحصَر في
/// [0, 100] ثم تُحوَّل إلى مبلغٍ مقرَّبٍ بقاعدة [FinancialUtils.round] نفسِها التي
/// يحسب بها السطرُ صافيَه — فالمعروضُ هو المحفوظُ.
double lineDiscountAmountFromPercentInput({
  required double lineSubtotal,
  required double percent,
}) {
  if (percent.isNaN || percent <= 0 || lineSubtotal <= 0) return 0.0;
  final p = percent > 100 ? 100.0 : percent;
  return FinancialUtils.round(lineSubtotal * p / 100.0);
}
