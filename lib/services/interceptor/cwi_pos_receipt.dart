part of '../client_write_interceptor.dart';

/// سند قبض البيع السريع من جهاز عميل (`POST /api/receipts`) — **متصلٌ فقط**،
/// على نمط [ClientChequeReceiptInterceptor]: لا صندوق صادر ولا صفّ محلّيّ.
/// النسخةُ المؤجَّلة كانت تُعاد بجلسة من سجّل الدخول لاحقاً، والصفُّ المحلّيّ
/// يبقى ولو رفض المضيف. السندُ العائد يصل بالسحب العامّ.
class ClientPosReceiptInterceptor {
  ClientPosReceiptInterceptor._();

  /// `null` حين لا تُعترَض الكتابة (مضيف/مستقلّ): المنادي يكتب محلّياً.
  /// يرمي [PosReceiptRejected] برسالة المضيف، أو [PosReceiptUnconfirmed] حين
  /// لا يُعرف هل قُيّد — وإعادةُ الإرسال بنفس [globalId] آمنة.
  static Future<({VoucherAllocationReply? allocation})?> submit({
    required double amount,
    required int partyId,
    required int safeId,
    required int userId,
    required String description,
    required String globalId,
    List<VoucherAllocationGuardRow> allocations = const [],
    String? method,
  }) async {
    if (!SyncInterceptor.isClientMode) return null;
    final db = _CwiCoreSupport.database;
    if (db == null) throw StateError('ClientWriteInterceptor not initialized');
    final safe = await (db.select(db.safes)..where((s) => s.id.equals(safeId)))
        .getSingleOrNull();
    final payload = <String, dynamic>{
      // المضيف يطبّق قيود البيع السريع على من يملك قبض الخزينة أيضاً.
      'posReceipt': true,
      'amount': amount,
      'category': 'customer_payment',
      'description': description,
      'partyId': partyId,
      'partyGlobalId': ?await ClientWriteInterceptor._lookupPartyGlobalId(partyId),
      'partyName': ?await ClientWriteInterceptor._lookupPartyName(partyId),
      'safeId': safeId,
      'safeGlobalId': safe?.globalId,
      'userId': userId,
      'globalId': globalId,
      if (allocations.isNotEmpty) ...{
        'allocations': await ClientAllocationWire.rows(db, allocations),
        'paymentMethod': method,
      },
    };
    final early = await ClientAllocationWire.refusalBeforeInvoice(
        db, payload['allocations']);
    if (early != null) throw PosReceiptRejected(early);
    await _CwiCoreSupport.enrichPayloadWithUsername(payload);
    if (WriteRouter.isMirrorActive) {
      MirrorConnectivity.ensureWritable();
      WriteRouter.stampBranchContext(payload);
    }
    final key = const Uuid().v7();
    payload['idempotency_key'] = key;
    ApprovalProofCarrier.instance.stamp(payload);
    try {
      final body = await SentLedger.send(
          db,
          'pos_receipts',
          'insert',
          payload,
          key,
          () => ClientWriteInterceptor._proxy
              .post('/api/receipts', payload, idempotencyKey: key));
      _CwiCoreSupport._refreshAfterWrite();
      return (
        allocation:
            VoucherAllocationReply.read(body, allocatedTotal(allocations)),
      );
    } on HostDataRestoredException catch (e) {
      throw PosReceiptRejected(e.message); // لم يُرسل: المزامنة موقوفة
    } on Exception catch (error) {
      final rejection = serverRejectionOf(error);
      if (rejection != null) throw PosReceiptRejected(rejection.message);
      debugPrint('[ClientInterceptor] quick-sale receipt unconfirmed: $error');
      throw PosReceiptUnconfirmed();
    }
  }
}
