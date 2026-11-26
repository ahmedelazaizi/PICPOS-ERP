// قواعد التحويل الجزئي والإلغاء لطلب البيع وعرض السعر (schema 201 P3-ج2) —
// دوالٌّ **نقيّة** مصدرٌ واحد للخادم والواجهة (لا قاعدةَ ولا واجهة هنا).
//
// المرجع: `.agents/qa/schema_201_spec_v2.md` §5 و§6 والملحق أ-9.
//  • «delivered» = مفوترٌ كلّياً؛ المفوترُ جزئياً يبقى `confirmed` ويُشتقّ
//    «محوَّل جزئياً» من `invoiced_qty` (لا حالةَ جديدة).
//  • حالةُ العرض: «محوَّل كلياً» (`converted`) حين تغطّي `converted_qty` كلَّ
//    الأسطر كاملةً، وإلا يبقى «معتمد» ويُشتقّ «محوَّل جزئياً».

/// سماحُ المقارنة العشرية (الكمياتُ كسريّة: 1.4 متر).
const double kConversionQtyEpsilon = 1e-9;

/// أقصى طول لسبب الإلغاء.
const int kCancelReasonMaxLength = 500;

/// قيمُ المتابعة التجارية للعرض (و-6) — بلا CHECK، يتحقّق الكاتبُ منها.
const List<String> kQuotationFollowupStatuses = ['sent', 'accepted', 'rejected'];

bool isValidQuotationFollowup(String? v) =>
    v != null && kQuotationFollowupStatuses.contains(v);

/// المتبقّي من السطر = الكمية − المحوَّل (لا يقلّ عن صفر).
double conversionRemainingQty(double quantity, double convertedOrInvoiced) {
  final r = quantity - convertedOrInvoiced;
  return r <= kConversionQtyEpsilon ? 0.0 : r;
}

/// سطرٌ للحساب: (الكمية، المحوَّل/المفوتر).
typedef ConversionLine = ({double quantity, double converted});

/// هل كلُّ الأسطر مغطّاةٌ بكميتها الكاملة؟ (مستند بلا أسطر ⇒ لا.)
bool conversionFullyCovered(Iterable<ConversionLine> lines) {
  var n = 0;
  for (final l in lines) {
    n++;
    if (conversionRemainingQty(l.quantity, l.converted) > 0) return false;
  }
  return n > 0;
}

/// هل حُوِّل شيءٌ ولم يكتمل؟ ⇒ «محوَّل جزئياً».
bool conversionPartiallyCovered(Iterable<ConversionLine> lines) {
  var any = false;
  for (final l in lines) {
    if (l.converted > kConversionQtyEpsilon) any = true;
  }
  return any && !conversionFullyCovered(lines);
}

/// حالةُ طلب البيع بعد تحويلٍ: `delivered` فقط حين تُغطّى **كلُّ** الأسطر بالكمية
/// الكاملة، وإلا تبقى [current] (المفوترُ جزئياً يبقى `confirmed`).
String salesOrderStatusAfterInvoicing(
        String current, Iterable<ConversionLine> lines) =>
    conversionFullyCovered(lines) ? 'delivered' : current;

/// حالةُ العرض بعد تحويلٍ إلى طلب: `converted` حين تُغطّى كلُّ الأسطر وإلا تبقى
/// [current] (معتمد).
String quotationStatusAfterConversion(
        String current, Iterable<ConversionLine> lines) =>
    conversionFullyCovered(lines) ? 'converted' : current;

/// يفحص سببَ الإلغاء: يرجع النصَّ المقصوص أو `null` إن كان فارغاً/طويلاً.
String? normalizeCancelReason(String? raw) {
  final t = raw?.trim() ?? '';
  if (t.isEmpty || t.length > kCancelReasonMaxLength) return null;
  return t;
}

/// يوزّع قيمةً رأسيّةً (خصم/ضريبة/إجمالي) على سطورٍ مختارةٍ بنسبة القيمة.
double prorateByValue(double headerValue, double selectedValue, double allValue) {
  if (allValue <= 0) return headerValue;
  final r = headerValue * (selectedValue / allValue);
  return (r * 100).roundToDouble() / 100;
}
