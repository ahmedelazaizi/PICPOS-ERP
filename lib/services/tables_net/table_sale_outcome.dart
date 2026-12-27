// بيعُ طاولةٍ أُرسل من الفرعي ولم يعد ردُّه: هل صدرت الفاتورة؟
//
// الثابتُ على الرئيسي أن الفاتورةَ وتثبيتَ دفعتها معاملةٌ واحدة، فحالةُ الدفعة هي
// الجواب. والسؤالُ يُحسَم ولا يُترك: دفعةٌ ما زالت معلّقةً **تُحرَّر**، وبعد تحريرها
// يستحيل أن تصدر الفاتورةُ ولو وصل الطلبُ متأخّراً.
import 'remote_table_apis.dart';
import 'table_replica_sync.dart';
import 'table_wire.dart';

/// معرّفُ الفاتورة على الرئيسي إن صدرت. وإلا يرمي: `host_unreachable` لم تصدر
/// ولن تصدر؛ و`outcome_unknown` تعذّر السؤال، فلا يُحصَّل مرّةً ثانية.
Future<int> settleUnansweredTableSale({
  required List<String> paymentGids,
  required String invoiceGlobalId,
  TablePaymentApi payments = const RemoteTablePayments(),
}) async {
  if (paymentGids.isEmpty) {
    // الرئيسي لا يقبل فاتورةَ طاولةٍ بلا حجز.
    throw TableApiException(TableErrorCode.hostUnreachable);
  }
  final actor = branchTableActor();

  Future<int?> issued() async {
    final state = await resendUntilAnswered(
        () => payments.status(actor, paymentGids.first));
    if (state.status != TablePaymentStatus.settled) return null;
    if (state.invoiceGlobalId != invoiceGlobalId) {
      throw TableApiException(TableErrorCode.paymentNotReserved);
    }
    return state.invoiceId;
  }

  try {
    final id = await issued();
    if (id != null) return id;
    for (final gid in paymentGids) {
      final command = ReleasePaymentCommand(
        idempotencyKey: newTableCommandKey(),
        paymentGid: gid,
        reason: 'انقطع رد الفاتورة',
      );
      await resendUntilAnswered(() => payments.release(actor, command));
    }
  } on TableApiException catch (e) {
    switch (e.code) {
      case TableErrorCode.paymentAlreadySettled:
        // التزمت الفاتورةُ بين السؤال والتحرير.
        final id = await issued();
        if (id != null) return id;
        rethrow;
      case TableErrorCode.hostUnreachable || TableErrorCode.outcomeUnknown:
        throw TableApiException(TableErrorCode.outcomeUnknown);
      default:
        rethrow;
    }
  }
  throw TableApiException(TableErrorCode.hostUnreachable);
}
