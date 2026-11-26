// واجهةُ مستودع سند التسليم — **مجرّدة** تعمل عليها الشاشةُ، وينفّذها
// `DeliveryNoteRepositoryImpl` (محلياً على المضيف/المستقل، وعبر HTTP على عميل
// الشبكة: الكتابةُ على المضيف فقط، بلا صفٍّ في الصندوق الصادر).
//
// دورةُ الحياة (schema_201_spec_v2 §2): **إصدار** من فاتورة (`not_delivered`)،
// ثم **تأكيدُ تسليم** (`delivered`)، أو **إلغاء** بسببٍ لغير المسلَّم. لا
// تعديلَ بعد الإصدار، ولا مسودّات.
//
// 🔴 **سند التسليم مستندُ شحنٍ بلا أثرٍ مخزنيٍّ ولا ماليّ**: ولذلك لا طريقةَ
// هنا تمسّ مخزوناً أو حركةً أو قيداً — ويحرس ذلك اختبارٌ يمسح هذا الملفَّ.
import '../models/delivery_note_draft.dart';

/// ملخّصُ فاتورةٍ في نتائج البحث.
class DeliveryInvoiceSummary {
  const DeliveryInvoiceSummary({
    required this.invoiceId,
    required this.invoiceNumber,
    this.partyName = '',
    this.invoiceDate,
    this.total = 0,
  });

  final int invoiceId;
  final String invoiceNumber;
  final String partyName;
  final DateTime? invoiceDate;
  final double total;
}

/// سطرُ قائمة الأذون في الشاشة الرئيسية.
class DeliveryNoteListItem {
  const DeliveryNoteListItem({
    required this.noteId,
    required this.noteNumber,
    required this.status,
    required this.invoiceId,
    required this.invoiceNumber,
    this.noteDate,
    this.partyName = '',
    this.cancelled = false,
    this.itemCount = 0,
    this.invoiceProgress = 0,
  });

  final int noteId;
  final String noteNumber;
  final DateTime? noteDate;
  final DeliveryNoteStatus status;
  final bool cancelled;
  final int invoiceId;
  final String invoiceNumber;
  final String partyName;
  final int itemCount;

  /// تقدّمُ تسليم الفاتورة (0..1) — رقمٌ مشتقٌّ لا حالةٌ مخزَّنة.
  final double invoiceProgress;
}

/// نتيجةُ الإصدار/التأكيد.
class DeliveryNoteSaveResult {
  const DeliveryNoteSaveResult({
    required this.noteId,
    required this.noteNumber,
  });
  final int noteId;
  final String noteNumber;
}

/// رفضٌ من المستودع/الخادم (مثلاً: تجاوزٌ للمتبقي حُسب داخل معاملة الإصدار).
/// [message] يُعرَض للمستخدم كما هو.
class DeliveryNoteRejected implements Exception {
  const DeliveryNoteRejected(this.message);
  final String message;

  @override
  String toString() => message;
}

/// رفضُ **تعارض**: تغيّر المتبقي على الفاتورة منذ فُتح الإذن (إذنٌ آخرُ صدر أو
/// مرتجعٌ وقع في الأثناء) أو أُكِّد الإذنُ/أُلغي من موظفٍ آخر. الرفضُ قاطع: لم
/// يُحفَظ شيء، فتعيد الواجهةُ تحميلَ الفاتورة وتُبقي ما أدخله المستخدم.
class DeliveryNoteConflict extends DeliveryNoteRejected {
  const DeliveryNoteConflict(super.message);
}

abstract class DeliveryNotePort {
  /// هل تدعم هذه الواجهةُ معاينةَ الطباعة؟ (`false` ⇒ يُخفى الزرّ.)
  bool get supportsPreview;

  /// بحثٌ نصيٌّ برقم الفاتورة (أو اسم العميل). فارغٌ ⇒ أحدثُ الفواتير.
  Future<List<DeliveryInvoiceSummary>> searchInvoices(String query);

  /// الفاتورةُ بأسطرها والمرتجعِ منها والأذونِ السابقة (غير المحذوفة)، أو `null`
  /// إن غابت.
  Future<DeliveryInvoiceInfo?> loadInvoice(int invoiceId);

  /// الرقمُ المتوقَّع (`DO-0000874`). **لا تستعمله الواجهةُ** بقرار المالك:
  /// الرقمُ «يُولَّد عند الإصدار» ويظهر الحقيقيُّ بعده.
  Future<String> peekNoteNumber();

  /// قائمةُ الأذون (الأحدثُ أولاً) بتصفيةٍ نصيةٍ اختيارية.
  Future<List<DeliveryNoteListItem>> listNotes({String query = ''});

  /// **يُصدِر** الإذنَ (`not_delivered`). [DeliveryNoteDraft.clientRequestId]
  /// ثابتٌ للإذن الجديد: المنفِّذُ يعامل تكرارَه إعادةَ محاولةٍ لا إذناً جديداً.
  /// يعيد الخادمُ حسابَ المتبقي داخل معاملته ويرفض بـ[DeliveryNoteConflict] أو
  /// [DeliveryNoteRejected].
  Future<DeliveryNoteSaveResult> issue(DeliveryNoteDraft draft);

  /// معاينةُ الطباعة **بلا حفظ** (إن كان [supportsPreview]).
  Future<void> previewPrint(DeliveryNoteDraft draft);

  /// يحمّل إذناً محفوظاً (أيَّ حالة) بأسطره وفاتورته، أو `null` إن غاب.
  Future<DeliveryNoteDraft?> loadNote(int noteId);

  /// **يؤكّد تسليمَ** إذنٍ صادر (بعد إعادة فحص المتبقي داخل المعاملة). التأكيدُ
  /// المكرَّر والتأكيدُ لملغى يُرفضان.
  Future<DeliveryNoteSaveResult> confirm(int noteId);

  /// يلغي إذناً **غيرَ مسلَّم** بسببٍ مكتوبٍ إلزاميّ. تبقى حالتُه
  /// `not_delivered` ويُسجَّل الإلغاءُ في أعمدةٍ مستقلة، فلا يُحتسب بعدها.
  Future<void> cancel(int noteId, String reason);
}
