/// سياسة منع تعديل وإلغاء فاتورة المبيعات بعد إصدارها (قرار الشركة و-2).
///
/// المرجع: `.agents/qa/schema_201_spec_v2.md` الملحق أ-3.
///
/// ── الإعداد ──────────────────────────────────────────────────────────────
/// المفتاح `invoice_edit_policy` في جدول `settings`، قيمتاه:
///   • `locked` — لا تعديل ولا إلغاء ولا حذف لفاتورة صادرة. **الافتراضي**
///     (غيابُ الصف = `locked`: قرارُ الشركة، والغلقُ هو الاتجاهُ الآمن).
///   • `open`   — **أُسقطت** (قرار المحاسب ح-7، P-1): تُعامَل كـ`locked`؛
///     المفتاح يبقى مخزَّناً بلا حذف، لكن لا أثرَ لأي قيمةٍ غير `locked`.
///
/// ── المزامنة (مقصود) ─────────────────────────────────────────────────────
/// المفتاح **ليس** في `kDeviceLocalSettingKeys`: هو قرارُ شركةٍ لا تفضيلُ
/// جهاز، فيُقرأ من المضيف ويهبط إلى العملاء بمزامنة الإعدادات العادية، ولا
/// يُحصَّن بقيمةٍ محلية. وكلُّ مسارٍ (DAO، مستودع، مضيف، صندوق صادر، واجهة)
/// يقرؤه عبر [InvoiceEditPolicy] وحده ولا يكرّر القراءة.
///
/// الدوالُّ تأخذ قارئَ إعدادٍ (`db.getSettingValue`) لا قاعدةً، فيصلح الملفُّ
/// للأجزاء `part of database.dart` التي لا تستورد شيئاً من الخارج.
library;

/// مفتاح الإعداد.
const kInvoiceEditPolicyKey = 'invoice_edit_policy';

/// قيمتا الإعداد.
const kInvoiceEditPolicyLocked = 'locked';
const kInvoiceEditPolicyOpen = 'open';

/// كودُ الرفض في جسم استجابة المضيف.
const kInvoiceLockedCode = 'invoice_locked';

/// رسالةُ الرفض الموحَّدة (عربية، صريحة). يطابقها صندوقُ العميل الصادر لتصنيف
/// الرفض نهائياً (راجع `isTerminalBusinessConflict`).
const kInvoiceLockedMessage =
    'لا يمكن تعديل أو إلغاء أو حذف فاتورة مبيعات بعد إصدارها. '
    'صحّح الخطأ بمردود مرتبط بالفاتورة الأصلية، أو صحّح طريقة الدفع '
    'بصلاحية «تصحيح طريقة دفع فاتورة».';

/// قارئُ إعدادٍ بالمفتاح (`db.getSettingValue`).
typedef InvoiceSettingReader = Future<String?> Function(String key);

/// رفضُ عمليةٍ على فاتورةٍ صادرة. استثناءُ أعمالٍ كـ`SalesVoidBlockedException`:
/// `toString()` يحمل الرسالةَ العربية وحدها فتعرضها طبقةُ الأخطاء كما هي،
/// ويحوّله المضيفُ إلى 409 بكود [kInvoiceLockedCode].
class InvoiceLockedException implements Exception {
  const InvoiceLockedException([this.message = kInvoiceLockedMessage]);
  final String message;
  @override
  String toString() => message;
}

/// القراءةُ الوحيدة للسياسة.
abstract final class InvoiceEditPolicy {
  /// للاختبارات فقط: تُبقي القيمةَ `open` فعّالةً كي تمارس اختباراتُ منطق
  /// الـDAO القديمةُ مسارَها (يضبطها `test/flutter_test_config.dart`). الإنتاجُ
  /// دائماً `false`، واختباراتُ السياسة تعيدها إلى `false` صراحةً.
  static bool debugHonorOpenValue = false;

  /// `true` دائماً (ح-7: يُمنع تعديلُ الفاتورة الصادرة منعاً باتاً): لا قيمةَ
  /// مخزَّنةً تفتحها. `open` المخزَّنةُ تُتجاهَل.
  static bool isLockedValue(String? raw) =>
      !(debugHonorOpenValue &&
          (raw ?? '').trim().toLowerCase() == kInvoiceEditPolicyOpen);

  /// هل الفواتيرُ الصادرةُ مقفلةٌ على هذا المخزن؟
  static Future<bool> isLocked(InvoiceSettingReader read) async =>
      isLockedValue(await read(kInvoiceEditPolicyKey));

  /// يرمي [InvoiceLockedException] تحت `locked`، وإلا لا شيء.
  static Future<void> assertEditable(InvoiceSettingReader read) async {
    if (await isLocked(read)) throw const InvoiceLockedException();
  }
}
