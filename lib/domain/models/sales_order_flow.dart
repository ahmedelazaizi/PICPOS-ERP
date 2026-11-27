// تسلسل طلب البيع المبسَّط (QA بند ٢) — مصدرٌ واحدٌ للمراحل والانتقالات.
//
// الحالات المخزَّنة (قديمةً وجديدة): draft · sent · confirmed · delivered ·
// cancelled. والمراحلُ الظاهرةُ للمستخدم ثلاث + إلغاء:
//   مسودة (draft، وsent القديمة) → مؤكد (confirmed، بلا حجز مخزون)
//   → مفوتر (delivered مع convertedToInvoiceId) / ملغى.
// و«تحويل إلى فاتورة» من «مؤكد» فقط (P3-ج3: التحويلُ الكلي يشترط الاعتماد
// كالجزئي)، وتصبح الحالةُ `delivered` (= «مفوتر»).
enum SalesOrderStage { draft, confirmed, invoiced, cancelled }

SalesOrderStage salesOrderStageOf(String status) => switch (status) {
      'confirmed' => SalesOrderStage.confirmed,
      'delivered' => SalesOrderStage.invoiced,
      'cancelled' => SalesOrderStage.cancelled,
      // draft + sent القديمة (لا مرحلةَ «مرسل» مستقلّة بعد اليوم) + أيُّ مجهول.
      _ => SalesOrderStage.draft,
    };

String salesOrderStageLabelAr(SalesOrderStage s) => switch (s) {
      SalesOrderStage.draft => 'مسودة',
      SalesOrderStage.confirmed => 'مؤكد',
      SalesOrderStage.invoiced => 'مفوتر',
      SalesOrderStage.cancelled => 'ملغي',
    };

/// انتقالاتُ الحالة المباشرة المسموحة (غير التحويل لفاتورة).
bool salesOrderTransitionAllowed(String from, String to) {
  if (from == to) return true;
  final f = salesOrderStageOf(from);
  switch (to) {
    case 'sent': // قديمة: تُقبَل من المسودة فقط ولا تُعرَض في الواجهة
      return f == SalesOrderStage.draft;
    case 'confirmed':
      return f == SalesOrderStage.draft || f == SalesOrderStage.cancelled;
    case 'draft':
      return f == SalesOrderStage.confirmed || f == SalesOrderStage.cancelled;
    case 'cancelled':
      return f == SalesOrderStage.draft || f == SalesOrderStage.confirmed;
    case 'delivered': // لا يُبلَغ إلا بالتحويل لفاتورة
      return false;
    default:
      return false;
  }
}

/// هل يظهر زرُّ «تحويل إلى فاتورة»؟ P3-ج3 (قرار المالك 2026-11-26): للمعتمد
/// فقط — التحويلُ الكلي يشترط الاعتماد كالجزئي؛ المسودة/المرسَل «اعتمد الطلب أولاً».
bool salesOrderCanConvert(String status, int? convertedInvoiceId) =>
    convertedInvoiceId == null &&
    salesOrderStageOf(status) == SalesOrderStage.confirmed;
