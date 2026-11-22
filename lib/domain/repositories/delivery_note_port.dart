// واجهةُ مستودع سند التسليم — **مجرّدة** تعمل عليها الشاشةُ (S6A.1).
//
// يُنفّذها مستودعُ S6C.1 لاحقاً فوق الجداول والـAPI. هنا ستُّ طرائق **لا غير**:
// بحثُ الفواتير، وتحميلُ فاتورةٍ بكلّ ما يلزم حسابَها، وحجزُ رقمٍ للعرض،
// والحفظُ مسودّةً، والحفظُ مع الاعتماد، ومعاينةُ الطباعة.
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

abstract class DeliveryNotePort {
  /// بحثٌ نصيٌّ برقم الفاتورة (أو اسم العميل). فارغٌ ⇒ أحدثُ الفواتير.
  Future<List<DeliveryInvoiceSummary>> searchInvoices(String query);

  /// الفاتورةُ بأسطرها والمرتجعِ منها والأذونِ السابقة، أو `null` إن غابت.
  Future<DeliveryInvoiceInfo?> loadInvoice(int invoiceId);

  /// الرقمُ المعروضُ قبل الحفظ (`DO-0000874`) — العرضُ وحدَه؛ الخادمُ يخصّص.
  Future<String> peekNoteNumber();

  /// يحفظ الإذنَ مسودّة (`status='draft'`).
  Future<DeliveryNoteSaveResult> saveDraft(DeliveryNoteDraft draft);

  /// يحفظ ويعتمد (`status='approved'`). يعيد الخادمُ فحصَ المتبقي داخل معاملته.
  Future<DeliveryNoteSaveResult> saveAndApprove(DeliveryNoteDraft draft);

  /// معاينةُ الطباعة **بلا حفظ**.
  Future<void> previewPrint(DeliveryNoteDraft draft);
}
