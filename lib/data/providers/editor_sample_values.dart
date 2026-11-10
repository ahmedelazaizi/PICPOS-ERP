// بيانُ العيّنة في كانفاس المحرّر: تفصيلُ الدفع.
//
// سيناريو العيّنة المشتركُ (`buildPrintScenarios`) لا يحمل `cashAmount` ولا
// `bankAmount` — فيُحَلّ `cash_paid` و`bank_paid` إلى `''` ويرسم الكانفاسُ صفوفَ
// «تفاصيل الدفع» بلا قيم (كان يرسم المفتاحَ الخام). والمطبوعُ الحقيقيّ يحملهما
// من الفاتورة. فتُكمَل هنا قيمُ الدفع الفارغةُ بتقسيمٍ نموذجيّ للمدفوع: ٦٠٪ نقداً
// والباقي بنكاً — لا يُغيَّر أيُّ مفتاحٍ غيرِ فارغٍ ولا سيناريو الاختبار نفسُه.

import '../../domain/printing/print_values.dart';

/// ‏60٪ من المدفوع نقداً في العيّنة.
const double kSampleCashShare = 0.6;

/// يُكمل `cash_*` و`bank_*` الفارغةَ في [values] من [payload]. ما كان فيه قيمةٌ
/// أو غابَ مفتاحُه من القالب يبقى كما هو (والنقرُ `click_*` يبقى فارغاً: لا
/// يُختلق دفعٌ بوسيلةٍ لم تُستعمل).
Map<String, String> withSamplePaymentSplit(
  Map<String, String> values,
  PrintPayload payload,
) {
  if (payload.cashAmount != null || payload.bankAmount != null) return values;
  final cash = payload.paid * kSampleCashShare;
  final bank = payload.paid - cash;
  String fmt(double v) => v.toStringAsFixed(payload.decimals);
  final out = {...values};
  for (final key in const ['cash_paid', 'cash_amount']) {
    if (out[key] == '') out[key] = fmt(cash);
  }
  for (final key in const ['bank_paid', 'bank_amount']) {
    if (out[key] == '') out[key] = fmt(bank);
  }
  return out;
}
