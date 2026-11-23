// واجهةُ مستودع سند التسليم — **مجرّدة** تعمل عليها الشاشةُ (S6A.1).
//
// يُنفّذها مستودعُ S6C.1 لاحقاً فوق الجداول والـAPI. هنا تسعُ طرائق **لا غير**:
// بحثُ الفواتير، وتحميلُ فاتورةٍ بكلّ ما يلزم حسابَها، والرقمُ المتوقَّع (لا
// تستعمله الواجهة)، والحفظُ مسودّةً، والحفظُ مع الاعتماد، ومعاينةُ الطباعة،
// وتحميلُ إذنٍ محفوظ، واعتمادُه، وإلغاؤه بسبب.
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

/// نتيجةُ الحفظ.
class DeliveryNoteSaveResult {
  const DeliveryNoteSaveResult({
    required this.noteId,
    required this.noteNumber,
  });
  final int noteId;
  final String noteNumber;
}

/// رفضٌ من المستودع/الخادم (مثلاً: تجاوزٌ للمتبقي حُسب داخل معاملة الاعتماد).
/// [message] يُعرَض للمستخدم كما هو.
class DeliveryNoteRejected implements Exception {
  const DeliveryNoteRejected(this.message);
  final String message;

  @override
  String toString() => message;
}

/// رفضُ **تعارض**: تغيّر المتبقي على الفاتورة منذ فُتح الإذن (إذنٌ آخرُ اعتُمد
/// في الأثناء) أو اعتُمد الإذنُ نفسُه من موظفٍ آخر. الرفضُ قاطع: لم يُحفَظ شيء،
/// فتعيد الواجهةُ تحميلَ الفاتورة وتُبقي ما أدخله المستخدم.
class DeliveryNoteConflict extends DeliveryNoteRejected {
  const DeliveryNoteConflict(super.message);
}

abstract class DeliveryNotePort {
  /// بحثٌ نصيٌّ برقم الفاتورة (أو اسم العميل). فارغٌ ⇒ أحدثُ الفواتير.
  Future<List<DeliveryInvoiceSummary>> searchInvoices(String query);

  /// الفاتورةُ بأسطرها والمرتجعِ منها والأذونِ السابقة، أو `null` إن غابت.
  Future<DeliveryInvoiceInfo?> loadInvoice(int invoiceId);

  /// الرقمُ المتوقَّع (`DO-0000874`). **لا تستعمله الواجهةُ** بقرار المالك:
  /// الرقمُ «يُولَّد عند الحفظ» ويظهر الحقيقيُّ بعده (المتوقَّعُ قد يختلف عند
  /// التزامن). بقيت الطريقةُ للتوافق مع المنفِّذ فقط.
  Future<String> peekNoteNumber();

  /// يحفظ الإذنَ مسودّة (`status='draft'`). [DeliveryNoteDraft.clientRequestId]
  /// ثابتٌ للمسودّة: المنفِّذُ يعامل تكرارَه إعادةَ محاولةٍ لا إذناً جديداً.
  Future<DeliveryNoteSaveResult> saveDraft(DeliveryNoteDraft draft);

  /// يحفظ ويعتمد (`status='approved'`). يعيد الخادمُ فحصَ المتبقي داخل معاملته
  /// ويرفض بـ[DeliveryNoteConflict] إن تغيّر المتبقي. المفتاحُ نفسُه يُرسَل مع
  /// كلّ إعادةِ محاولةٍ بعد انقطاع.
  Future<DeliveryNoteSaveResult> saveAndApprove(DeliveryNoteDraft draft);

  /// معاينةُ الطباعة **بلا حفظ**.
  Future<void> previewPrint(DeliveryNoteDraft draft);

  /// يحمّل إذناً محفوظاً (أيَّ حالة) بأسطره وفاتورته، أو `null` إن غاب.
  Future<DeliveryNoteDraft?> loadNote(int noteId);

  /// يعتمد إذناً محفوظاً **مسودّةً** (بعد فحص المتبقي داخل المعاملة). الاعتمادُ
  /// المكرَّر يُرفض. [clientRequestId] لمنع الازدواج عند إعادة المحاولة.
  Future<DeliveryNoteSaveResult> approveNote(
    int noteId, {
    String? clientRequestId,
  });

  /// يلغي إذناً بسببٍ مكتوب. يبقى الإذنُ ظاهراً بحالة «ملغى» ولا يُحتسب.
  Future<void> cancelNote(int noteId, String reason);
}
