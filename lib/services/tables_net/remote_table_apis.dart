// واجهاتُ العقد الثلاثُ على الجهاز الفرعي: طلبٌ واحدٌ إلى الرئيسي لكلِّ نداء.
//
// لا تكتب محلياً ولا تصفّ شيئاً. وإعادةُ المحاولة ليست هنا: المستدعي يعيد **الأمرَ
// نفسَه** (بمفتاحه) عبر [resendUntilAnswered].
import 'dart:convert';

import '../server_proxy.dart';
import 'host_tables_feature.dart';
import 'table_wire.dart';

/// أمرٌ يطبع الرئيسي داخله (حدُّه ٢٠ ث للتذكرة). ما زاد يُعاد بمفتاحه، والرئيسي
/// ينتظر نهايةَ الطباعة الأولى ولا يطبع ثانيةً.
const Duration _printingTimeout = Duration(seconds: 30);

const _printingOps = {TableOp.cart, TableOp.reprint};

const int _sendAttempts = 3;
const Duration _resendPause = Duration(milliseconds: 500);

/// يرسل، ويعيد الإرسالَ ما دام الردُّ ضائعاً.
///
/// أمرٌ لم يُرسَل أصلاً (`host_unreachable`) يفشل فوراً. أما إن ضاع ردُّ محاولةٍ
/// سابقةٍ ثم انقطع الرئيسي فالنتيجةُ `outcome_unknown`: قد يكون الأمرُ نُفِّذ.
Future<T> resendUntilAnswered<T>(Future<T> Function() send) async {
  var unanswered = false;
  for (var attempt = 1;; attempt++) {
    try {
      return await send();
    } on TableApiException catch (e) {
      if (e.code == TableErrorCode.outcomeUnknown) {
        unanswered = true;
      } else if (e.code != TableErrorCode.hostUnreachable || !unanswered) {
        rethrow;
      }
      if (attempt == _sendAttempts) {
        throw TableApiException(TableErrorCode.outcomeUnknown);
      }
    }
    await Future<void>.delayed(_resendPause * attempt);
  }
}

Future<Map<String, dynamic>> _send(TableCommand command) =>
    _ask(command.op, command.pathParams, command: command);

Future<Map<String, dynamic>> _ask(
  TableOp op,
  Map<String, String> params, {
  TableCommand? command,
  String query = '',
}) async {
  await requireTablesHost(v2: op.needsV2);
  final proxy = ServerProxy.instance;
  if (!proxy.hasSessionToken()) await proxy.ensureSession();

  Future<(int, String)> exchange() async {
    try {
      return await proxy.sendTableRequest(
        op.method,
        '${op.path(params)}$query',
        body: command?.toBody(),
        idempotencyKey: command?.idempotencyKey,
        approvalProof: command?.approvalProof,
        timeout: _printingOps.contains(op)
            ? _printingTimeout
            : ServerProxy.requestTimeout,
      );
    } on Exception {
      // القراءةُ لا أثرَ لها يُجهَل.
      throw TableApiException(command == null
          ? TableErrorCode.hostUnreachable
          : TableErrorCode.outcomeUnknown);
    }
  }

  var (status, body) = await exchange();
  if (status == 401) {
    // جلسةٌ انتهت: الأمرُ لم يُنفَّذ، فتُجدَّد ويُعاد مرّةً.
    proxy.invalidateSessionToken();
    await proxy.ensureSession();
    if (proxy.hasSessionToken()) (status, body) = await exchange();
  }
  if (status < 200 || status >= 300) {
    throw TableApiException.fromResponse(status, body);
  }
  return jsonDecode(body) as Map<String, dynamic>;
}

/// أمرُ طاولةٍ إلى الرئيسي بلا واجهةٍ خاصّةٍ به (رأسُ الطلب والحجز).
Future<TableCommandResult> sendTableCommand(TableCommand command) async =>
    TableCommandResult.fromJson(await _send(command));

class RemoteTableCommands implements TableCommandsApi {
  const RemoteTableCommands();

  static Future<TableCommandResult> _run(TableCommand command) async =>
      TableCommandResult.fromJson(await _send(command));

  @override
  Future<TableLiveSnapshot> live(
    TableActor actor, {
    List<String> alsoOrderGids = const [],
  }) async =>
      TableLiveSnapshot.fromJson(await _ask(TableOp.live, const {},
          query: alsoOrderGids.isEmpty
              ? ''
              : '?alsoOrderGids='
                  '${alsoOrderGids.map(Uri.encodeQueryComponent).join(',')}'));

  @override
  Future<TableCommandResult> open(TableActor actor, OpenTableCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> setStatus(
          TableActor actor, SetTableStatusCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> discardEmptyOrder(
          TableActor actor, DiscardEmptyOrderCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> setDiscount(
          TableActor actor, SetOrderDiscountCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> setTax(
          TableActor actor, SetOrderTaxCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> setItemNotes(
          TableActor actor, SetItemNotesCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> requestBill(
          TableActor actor, RequestBillCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> transfer(
          TableActor actor, TransferOrderCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> merge(
          TableActor actor, MergeOrdersCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> cancel(
          TableActor actor, CancelOrderCommand command) =>
      _run(command);

  @override
  Future<TableCommandResult> close(
          TableActor actor, CloseOrderCommand command) =>
      _run(command);
}

class RemoteTablePayments implements TablePaymentApi {
  const RemoteTablePayments();

  static Future<TablePaymentResult> _run(TableCommand command) async =>
      TablePaymentResult.fromJson(await _send(command));

  @override
  Future<TablePaymentResult> reserve(
          TableActor actor, ReservePaymentCommand command) =>
      _run(command);

  @override
  Future<TablePaymentState> status(TableActor actor, String paymentGid) async =>
      TablePaymentState.fromJson(
          await _ask(TableOp.paymentStatus, {'paymentGid': paymentGid}));

  @override
  Future<TablePaymentResult> release(
          TableActor actor, ReleasePaymentCommand command) =>
      _run(command);

  @override
  Future<TablePaymentResult> confirm(
          TableActor actor, ConfirmPaymentCommand command) =>
      _run(command);

  @override
  Future<TablePaymentResult> resolve(
          TableActor actor, ResolvePaymentCommand command) =>
      _run(command);
}

class RemoteTableKitchen implements TableKitchenApi {
  const RemoteTableKitchen();

  @override
  Future<TableCartResult> submitCart(
          TableActor actor, SubmitTableCartCommand command) async =>
      TableCartResult.fromJson(await _send(command));

  @override
  Future<KitchenTicketResult> reprint(
          TableActor actor, ReprintWorkOrderCommand command) async =>
      KitchenTicketResult.fromJson(await _send(command));

  @override
  Future<WorkOrderState> setStatus(
          TableActor actor, SetWorkOrderStatusCommand command) async =>
      WorkOrderState.fromJson(await _send(command));
}
