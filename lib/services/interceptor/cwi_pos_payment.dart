part of '../client_write_interceptor.dart';

/// سندُ صرف العميل من البيع السريع على جهاز عميل (`POST /api/expenses` بعلَم
/// `posPayment`، لأن `/api/vouchers` محجوبٌ في «لايت»). **متصلٌ فقط**: الصلاحيةُ
/// والرصيدُ والدرجُ تُفحص على المضيف لحظةَ الصرف، فلا صندوقَ صادر ولا صفَّ محلّيّ.
class ClientPosPaymentInterceptor {
  ClientPosPaymentInterceptor._();

  /// `null` حين لا تُعترَض الكتابة (مضيف/مستقلّ). يرمي [PosPaymentRejected]
  /// برسالة المضيف، أو [PosPaymentUnconfirmed] حين لا يُعرف هل قُيّد.
  static Future<PosPaymentResult?> submit(PosPaymentRequest r) async {
    if (!SyncInterceptor.isClientMode) return null;
    final db = _CwiCoreSupport.database;
    if (db == null) throw StateError('ClientWriteInterceptor not initialized');
    final safe = r.safeId == null ? null : await db.getSafeById(r.safeId!);
    // لا `_lookupPartyGlobalId`: تولّد معرّفاً لمن لا معرّف له، والمضيفُ يجهله.
    final partyGid = r.partyId == null
        ? null
        : (await db.getPartyById(r.partyId!))?.globalId;
    if (partyGid == null || partyGid.isEmpty) {
      // رقمُه المحلّيّ قد يكون لعميلٍ آخر على المضيف.
      throw PosPaymentRejected('customer_unsynced',
          tr('لم يُزامَن هذا العميل بعد. أعد المحاولة بعد اكتمال المزامنة.'));
    }
    final payload = <String, dynamic>{
      'posPayment': true,
      'amount': r.amount,
      'category': kCustomerRefundCategory,
      'reason': r.reason,
      'description': r.description,
      'partyId': r.partyId,
      'partyGlobalId': partyGid,
      'safeId': r.safeId,
      'safeGlobalId': ?safe?.globalId,
      'userId': r.userId,
      'globalId': r.globalId,
    };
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
          'pos_payments',
          'insert',
          payload,
          key,
          () => ClientWriteInterceptor._proxy
              .post('/api/expenses', payload, idempotencyKey: key));
      _CwiCoreSupport._refreshAfterWrite();
      return (
        id: 0,
        voucherNumber: body['voucherNumber'] as String? ?? '',
        duplicate: body['duplicate'] == true,
      );
    } on HostDataRestoredException catch (e) {
      // لم يُرسل: المزامنة موقوفة.
      throw PosPaymentRejected(kHostDataRestoredCode, e.message);
    } on Exception catch (error) {
      final rejection = serverRejectionOf(error);
      if (rejection == null) {
        debugPrint('[ClientInterceptor] quick-sale payment unconfirmed: $error');
        throw const PosPaymentUnconfirmed();
      }
      if (rejection.statusCode != 403) {
        throw PosPaymentRejected(
            rejection.code ?? 'rejected', rejection.message);
      }
      // نصُّ بوّابة الصلاحية إنجليزيّ للسجلّ، لا للكاشير.
      throw PosPaymentRejected(
          kPosPaymentDenied,
          rejection.code == 'approval_required'
              ? tr('سند الصرف يحتاج موافقة المدير')
              : tr('ليس لديك صلاحية سند الصرف للعميل على الجهاز الرئيسي'));
    }
  }
}
