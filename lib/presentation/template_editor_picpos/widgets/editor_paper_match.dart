// أيُّ شريحةِ ورقٍ تُضاء في شريط المحرّر لعرضِ المستند الحاليّ.
//
// ⚠️ **عرضُ المستند ليس عرضَ الورق المخزَّن** على الحراريّ: `buildPaper` يطرح
// ٨ مم هامشاً عتاديّاً عند القراءة (٨٠ ⇒ ٧٢ · ٥٨ ⇒ ٥٠). فمقارنةُ عرضِ المستند
// بعرض الشريحة وحدَها كانت تترك شريحتَي 80mm و58mm مطفأتَين لقالبٍ مخزَّنٍ
// بـ٨٠ والمكتبةُ تقول عنه «80mm». وبعد نقرِ الشريحة يحمل المستندُ عرضَها كما هو
// (٨٠) حتى الحفظ — فيُقبل الشكلان.
//
// وعرضٌ لا يطابق أيَّ شريحةٍ بأيٍّ من الشكلين (ورقٌ مخصَّص) لا يُضيء شيئاً.

/// ما يطرحه `TemplateRenderPipeline.buildPaper` من عرض الورق الحراريّ.
const double kThermalUnprintableMm = 8;

/// أكبرُ عرضِ ورقٍ يُعدّ حراريّاً في `buildPaper` (`paperWidth <= 80`).
const double kThermalMaxPaperMm = 80;

/// هل تُضاء الشريحةُ ذاتُ العرض [chipWidthMm] لمستندٍ عرضُه [documentWidthMm]؟
bool paperChipOn({
  required double documentWidthMm,
  required double chipWidthMm,
}) {
  if (documentWidthMm == chipWidthMm) return true;
  return chipWidthMm <= kThermalMaxPaperMm &&
      documentWidthMm == chipWidthMm - kThermalUnprintableMm;
}
