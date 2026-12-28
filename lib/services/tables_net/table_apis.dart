// واجهاتُ الطاولة الثلاث. تُستورَد عبر `table_wire.dart`.
//
// تنفّذها على الرئيسي خدماتُ `tables_net`، وعلى الفرعي الخدماتُ البعيدة؛
// وتستدعيها المساراتُ. كلُّها ترمي `TableApiException` وحدَها، ولا تعيد المحاولةَ
// بنفسها: إعادةُ الأمر قرارُ المستدعي، وبالمفتاح نفسِه.
import 'table_wire.dart';

/// من أين جاء الأمر.
enum TableOrigin { host, branch, phone }

/// الفاعل. على الرئيسي يُشتقّ من الجلسة والجهاز، ولا يُقرأ من الجسم. على الفرعي
/// يمرّر المستدعي مستخدمَه الحاليَّ ولا يُرسَل.
class TableActor {
  const TableActor({
    required this.userId,
    required this.userName,
    required this.origin,
    this.deviceId,
    this.branchId,
    this.canDiscount = false,
    this.canCancelSent = false,
  });
  final int userId;
  final String userName;
  final TableOrigin origin;
  final String? deviceId;
  final int? branchId;

  /// صلاحيةُ `tables_discount`؛ تحكم نقلَ خصم المصدر عند الدمج.
  final bool canDiscount;

  /// صلاحيةُ `tables_cancel`: تحكم إنقاصَ ما وصل المطبخ من جهازٍ آخر. وعلى
  /// الرئيسي نفسِه تسألها الشاشةُ (أو موافقةَ المدير) قبل الأمر.
  final bool canCancelSent;
  bool get mayReduceSent => origin == TableOrigin.host || canCancelSent;

  /// أسعارُ الهاتف تُهمَل ويُعاد تسعيرُها على الرئيسي.
  bool get repricesOnHost => origin == TableOrigin.phone;
}

/// أوامرُ الطاولة والطلب، واللقطةُ الحيّة.
///
/// كلُّ أمرٍ على الرئيسي معاملةٌ واحدة: تكرارٌ ← أقفال ← حرّاس ← كتابة ←
/// تخزينُ النتيجة ← سطرُ `ActivityLogs`، ثم بعد الالتزام بثُّ [kTableNetTables].
/// أيُّ تغييرِ بنودٍ (ومنه النقلُ الجزئيُّ والدمج) وعلى أحد طلبَيه حجزٌ معلّق
/// يُرفَض بـ`table_payment_in_progress`.
abstract interface class TableCommandsApi {
  /// قراءةٌ بلا مفتاح تكرار. [alsoOrderGids] طلباتٌ يعرفها المستدعي حيّةً وقد
  /// تكون أُغلقت، ليشذّب صفوفَها.
  Future<TableLiveSnapshot> live(
    TableActor actor, {
    List<String> alsoOrderGids = const [],
  });

  /// `openTable` أو `openNewOrderOnPaidTable` بحسب `onPaidTable`.
  Future<TableCommandResult> open(TableActor actor, OpenTableCommand command);

  Future<TableCommandResult> setStatus(
      TableActor actor, SetTableStatusCommand command);

  Future<TableCommandResult> discardEmptyOrder(
      TableActor actor, DiscardEmptyOrderCommand command);

  Future<TableCommandResult> setDiscount(
      TableActor actor, SetOrderDiscountCommand command);

  Future<TableCommandResult> setTax(
      TableActor actor, SetOrderTaxCommand command);

  Future<TableCommandResult> setItemNotes(
      TableActor actor, SetItemNotesCommand command);

  Future<TableCommandResult> requestBill(
      TableActor actor, RequestBillCommand command);

  /// كلّيّ أو جزئيّ. الهدفُ متاح، والمصدرُ لم يُدفَع منه شيء.
  Future<TableCommandResult> transfer(
      TableActor actor, TransferOrderCommand command);

  Future<TableCommandResult> merge(
      TableActor actor, MergeOrdersCommand command);

  /// يُرفَض إن دُفع منه شيءٌ أو وُجد حجزٌ معلّق.
  Future<TableCommandResult> cancel(
      TableActor actor, CancelOrderCommand command);

  /// مدفوعٌ كاملاً وبلا حجزٍ معلّق.
  Future<TableCommandResult> close(
      TableActor actor, CloseOrderCommand command);
}

/// الدفع: حجزٌ ثم فاتورةٌ تثبّته في معاملتها.
abstract interface class TablePaymentApi {
  /// ذرّيٌّ لكلِّ حصص الأمر. `paymentGid` موجودٌ بالطلب والمبلغ نفسِهما يعيد
  /// حالتَه ولا يحجز ثانيةً (حتى بمفتاح تكرارٍ آخر)، وبغيرهما
  /// `table_payment_mismatch`. حجزٌ معلّقٌ خارج الأمر
  /// `table_payment_in_progress`.
  Future<TablePaymentResult> reserve(
      TableActor actor, ReservePaymentCommand command);

  /// قراءة. الغائبُ `TablePaymentStatus.notFound` لا خطأ.
  Future<TablePaymentState> status(TableActor actor, String paymentGid);

  /// المعلّقُ يُحرَّر؛ الغائبُ نجاحٌ (`notFound`)؛ المثبَّتُ
  /// `table_payment_already_settled`.
  Future<TablePaymentResult> release(
      TableActor actor, ReleasePaymentCommand command);

  /// للاستئناف فقط: فاتورةٌ نوعُها `table` موجودةٌ على الرئيسي. المثبَّتُ عليها
  /// نفسِها نجاح.
  Future<TablePaymentResult> confirm(
      TableActor actor, ConfirmPaymentCommand command);

  /// حسمُ حجزٍ عالقٍ ومعه كلُّ المعلّق على طلبه. الغائبُ نجاحٌ (`notFound`)؛
  /// المثبَّتُ `table_payment_already_settled`. والتحريرُ يُرفَض إن وُجدت فاتورةٌ
  /// بمبلغه لم تُربط: يُعاد الأمرُ بها.
  Future<TablePaymentResult> resolve(
      TableActor actor, ResolvePaymentCommand command);
}

/// خطّافُ الرئيسي داخل معاملة الفاتورة (`api_sales_handler`). لا ينفّذه الفرعي.
///
/// الثابت: فاتورةُ `table` موجودةٌ ⇔ دفعاتُها `settled`، في معاملةٍ واحدة.
abstract interface class TableSaleLink {
  /// يُنادى **داخل** معاملة الفاتورة لكلِّ فاتورةٍ نوعُها `table`: يقفل الطلبَ
  /// ويثبّت [paymentGids] على [invoiceId]. يرمي فتتراجع الفاتورةُ كلُّها:
  /// قائمةٌ فارغة `table_payment_required`؛ معرّفٌ ليس معلّقاً
  /// `table_payment_not_reserved`؛ حصصٌ من أكثرَ من طلبٍ أو مجموعٌ لا يساوي
  /// [invoiceTotal] `table_payment_mismatch`. وتكرارُ الفاتورة نفسِها يُحسَم قبله
  /// بحارس `globalId` القائم.
  Future<void> settleWithinSale({
    required TableActor actor,
    required List<String> paymentGids,
    required int invoiceId,
    required double invoiceTotal,
  });
}

/// السلّةُ والمطبخ.
abstract interface class TableKitchenApi {
  /// معاملةٌ واحدة: `base` ← حجزٌ معلّق ← إجماليٌّ دون المدفوع ← تذاكرُ الفرق
  /// (إن طُلب) ← مطابقةُ البنود ← تخزينُ النتيجة بـ`printed: false`. ثم **بعد
  /// الالتزام** يطبع الرئيسي ويحدّث النتيجةَ المخزَّنة. إعادةُ المفتاح تعيد
  /// المخزَّنَ ولا تنشئ تذاكرَ ولا تطبع.
  Future<TableCartResult> submitCart(
      TableActor actor, SubmitTableCartCommand command);

  Future<KitchenTicketResult> reprint(
      TableActor actor, ReprintWorkOrderCommand command);

  Future<WorkOrderState> setStatus(
      TableActor actor, SetWorkOrderStatusCommand command);
}

/// خدماتُ الرئيسي الأربعُ كما تتلقّاها المسارات؛ وفي الاختبار تُمرَّر بدائلُ.
class TableHostServices {
  const TableHostServices({
    required this.commands,
    required this.payments,
    required this.saleLink,
    required this.kitchen,
  });
  final TableCommandsApi commands;
  final TablePaymentApi payments;
  final TableSaleLink saleLink;
  final TableKitchenApi kitchen;
}

/// ما تحتاجه طابعةُ تذكرةِ مطبخ.
class KitchenTicketPrintJob {
  const KitchenTicketPrintJob({
    required this.ticket,
    required this.tableName,
    this.categoryName,
    this.orderType,
    this.orderNote,
    required this.lines,
  });
  final KitchenTicketResult ticket;
  final String tableName;
  final String? categoryName;
  final String? orderType;
  final String? orderNote;
  final List<({String name, double quantity, String? note})> lines;
}

/// ترمي عند فشل الطباعة.
typedef KitchenTicketPrinter = Future<void> Function(KitchenTicketPrintJob job);

/// فتحةُ الاختبار: حين تُضبَط يطبع تنفيذُ المطبخ بها بدل الطابعة الحقيقية.
KitchenTicketPrinter? debugKitchenTicketPrinter;
