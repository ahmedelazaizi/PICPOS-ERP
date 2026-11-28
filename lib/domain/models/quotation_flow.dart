// خريطة انتقالات حالة عرض السعر (P5-أ، خطر خ-11) — دالة **نقية** بلا تبعيات.
//
// الحالاتُ المخزَّنة في `quotations.status` (نصٌّ بلا CHECK) فعلاً في الكود:
//   draft      مسودة (الافتراضي عند الإنشاء)
//   approved   معتمد — يحرسه `quotes_manage` (مسارات المضيف في
//              api_sales_conversion_handler.dart)
//   converted  محوَّل (كلياً: فاتورة مباشرة، أو تغطية كل الأسطر بطلبات)
//   cancelled  ملغى — بسببٍ إلزامي (`cancelQuotation`)
// «منتهٍ» يُشتقّ من `validityDate` ولا يُكتب، والمتابعة التجارية
// (sent/accepted/rejected) عمودٌ منفصل `followup_status`: لا حالاتٍ هنا.
//
// الانتقالات المسموحة (غير الإلغاء الذي يمرّ بمساره بسببٍ):
//   draft    → approved   اعتماد
//   draft    → converted  تحويلٌ مباشر إلى فاتورة من مسودة (مسارٌ حقيقيّ:
//                          `QuotationConversionService` يقبل draft وapproved)
//   approved → converted  تحويلٌ مباشر/كلّي
//   draft|approved → cancelled
// وما عداها مرفوض؛ و`from == to` مقبولٌ (إعادةُ إرسالٍ بلا أثر).
// `converted` و`cancelled` نهائيتان عبر هذا المسار (إعادةُ العرض إلى
// «معتمد» عند إلغاء طلبٍ مشتقٍّ تكتبها `cancelSalesOrder` مباشرةً لا من هنا).

/// القيم المخزَّنة الصالحة لـ`quotations.status` عبر مسار تغيير الحالة.
const Set<String> kQuotationStatuses = {
  'draft',
  'approved',
  'converted',
  'cancelled',
};

/// هل الانتقال [from] → [to] مسموح؟
bool quotationTransitionAllowed(String from, String to) {
  if (!kQuotationStatuses.contains(to) || !kQuotationStatuses.contains(from)) {
    return false;
  }
  if (from == to) return true;
  switch (from) {
    case 'draft':
      return to == 'approved' || to == 'converted' || to == 'cancelled';
    case 'approved':
      return to == 'converted' || to == 'cancelled';
    default: // converted / cancelled نهائيتان
      return false;
  }
}
