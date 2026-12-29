part of '../client_write_interceptor.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Vouchers (E-fix ١) — سندا القبض والصرف من جهاز العميل
//
// حمولةٌ واحدةٌ إلى `/api/vouchers/<receipt|payment>` (‏`ApiVoucherHandler`)
// تحمل ما يكتبه الجهازُ الرئيسيُّ كلَّه: التحويلَ المحاسبيّ وحسابَ الخزينة،
// والمستفيدَ من الدليل، وورقةَ دفتر السندات، وحقولَ العملة. ختمُ المندوب
// والخط يحلّه الخادمُ من خط العميل (نفسُ نهج المبيعات).
//
// ⚠️ **ملفٌّ مستقلّ** لأنّ `cwi_sync_foundation.dart` و`cwi_commerce.dart`
//    على حدّ بوّابة الحجم.
//
// عقدُ الفشل يختلف عن `_tryOrQueue` عمداً: **رفضُ الخادم يُرمى** (ورقةٌ خارج
// المدى أو مكرّرة يجب أن يقرأها المستخدم) ولا يُصفّ؛ وانقطاعُ الشبكة وحدَه
// يُصفّ في صندوق الصادر (عميل) أو يُرمى `MirrorOfflineException` (مرآة).
// إعادةُ الإرسال آمنة: الخادمُ يعيد الصفَّ القائم لنفس `globalId`.
// ═══════════════════════════════════════════════════════════════════════════

/// Outbox table name for a queued voucher (see `OfflineSyncWorker`).
const kVoucherOutboxTable = 'vouchers';

class ClientVoucherInterceptor {
  ClientVoucherInterceptor._();

  /// `null` when writes are not intercepted (server / standalone): the caller
  /// writes locally. Otherwise the server's id, or `queued` when offline.
  ///
  /// [allocations] settle invoices on the host (LAN-1); `allocation` is what it
  /// did with them (`null` while queued: the outbox replay announces it).
  /// [dialog]: the two treasury dialogs keep `/api/receipts` and
  /// `/api/expenses`, whose permissions their users hold.
  static Future<
      ({
        int? serverId,
        bool queued,
        VoucherAllocationReply? allocation
      })?> submit({
    required bool isReceipt,
    required bool transfer,
    required String globalId,
    required double amount,
    required String category,
    double discount = 0,
    String? description,
    int? partyId,
    int? safeId,
    int? treasuryAccountId,
    int? beneficiaryAccountId,
    int? costCenterId,
    int? branchId,
    int? userId,
    String? paperType,
    int? bookId,
    int? bookNumber,
    int? currencyId,
    double? exchangeRate,
    double? foreignAmount,
    String? reason,
    List<VoucherAllocationGuardRow> allocations = const [],
    String? method,
    bool dialog = false,
  }) async {
    if (!SyncInterceptor.isClientMode) return null;
    final db = _CwiCoreSupport.database;
    if (db == null) throw StateError('ClientWriteInterceptor not initialized');
    await db.guardCashCustomerVoucher(
        isReceipt: isReceipt,
        partyId: partyId,
        accountId: beneficiaryAccountId,
        settled: amount + discount,
        cheque: _CwiCoreSupport.isCheque(paperType));
    // PERM-1: before anything is written or queued.
    if (!isReceipt &&
        !transfer &&
        (discount > 0 || await _isBank(db, safeId))) {
      await requireHostVoucherFeature();
    }
    final payload = await buildPayload(
      db,
      isReceipt: isReceipt,
      transfer: transfer,
      globalId: globalId,
      amount: amount,
      category: category,
      discount: discount,
      description: description,
      partyId: partyId,
      safeId: safeId,
      treasuryAccountId: treasuryAccountId,
      beneficiaryAccountId: beneficiaryAccountId,
      costCenterId: costCenterId,
      branchId: branchId,
      userId: userId,
      paperType: paperType,
      bookId: bookId,
      bookNumber: bookNumber,
      currencyId: currencyId,
      exchangeRate: exchangeRate,
      foreignAmount: foreignAmount,
      reason: reason,
    );
    final wire = await ClientAllocationWire.rows(db, allocations);
    if (wire.isNotEmpty) {
      payload['allocations'] = wire;
      payload['paymentMethod'] = method;
    }
    if (dialog) {
      payload['dialog'] = true;
      // The dialogs' endpoint reads the chosen account under its older name.
      payload['linkedAccountId'] = beneficiaryAccountId;
    }
    await _CwiCoreSupport.enrichPayloadWithUsername(payload);
    final mirror = WriteRouter.isMirrorActive;
    if (mirror) {
      MirrorConnectivity.ensureWritable();
      WriteRouter.stampBranchContext(payload);
    }
    final key = const Uuid().v7();
    payload['idempotency_key'] = key;
    ApprovalProofCarrier.instance.stamp(payload); // P5: survives the outbox
    Future<({int? serverId, bool queued, VoucherAllocationReply? allocation})>
        queue({bool waits = false}) async {
      final row = await db.addToSyncOutbox(
        tableName: kVoucherOutboxTable,
        recordId: globalId,
        operation: 'insert',
        payload: payload,
        idempotencyKey: key,
      );
      if (waits) {
        await ClientAllocationWire._explain(
            db, row, ClientAllocationWire.waitingReason);
      }
      await _cacheCashReceipt(db, payload, partyId: partyId, safeId: safeId);
      return (serverId: null, queued: true, allocation: null);
    }

    if (!mirror &&
        !WriteRouter.isWebClient &&
        await ClientAllocationWire.awaitsInvoice(db, wire)) {
      final queued = await queue(waits: true);
      _CwiCoreSupport._refreshAfterWrite();
      return queued;
    }
    try {
      final body = await SentLedger.send(
          db,
          kVoucherOutboxTable,
          'insert',
          payload,
          key,
          () => ClientWriteInterceptor._proxy
              .submitVoucher(payload, idempotencyKey: key));
      _CwiCoreSupport._refreshAfterWrite();
      await _cacheCashReceipt(db, payload, partyId: partyId, safeId: safeId);
      return (
        serverId: body['serverId'] as int?,
        queued: false,
        allocation:
            VoucherAllocationReply.read(body, allocatedTotal(allocations)),
      );
    } catch (error) {
      _CwiCoreSupport.throwIfCashCustomer(error);
      if (category == kCustomerRefundCategory) {
        final rejection = serverRejectionOf(error);
        if (rejection != null) {
          // رفضُ المضيف (سقف/صلاحية/سبب) يصل المستخدمَ برسالته الحقيقية.
          throw CustomerRefundException(
              rejection.code ?? 'refund_rejected', rejection.message);
        }
      }
      if (!_CwiCoreSupport._isNetworkException(error)) {
        // The dialogs always queued what the host never answered for (an
        // expired session, a 5xx); only its refusal reaches the operator.
        if (dialog && !mirror && serverRejectionOf(error) == null) {
          return queue();
        }
        rethrow;
      }
      // استرداد العميل **لا يُصفّ**: سقفُه يُفحص على المضيف لحظةَ التنفيذ.
      if (category == kCustomerRefundCategory) {
        throw const CustomerRefundException('refund_needs_server',
            'استرداد العميل يتطلب الاتصال بالخادم لفحص المتاح للاسترداد.');
      }
      if (mirror) throw MirrorOfflineException.network(error.toString());
      return queue();
    }
  }

  /// The wire payload, built from the CLIENT's [db]: every local id travels
  /// with the identity the server resolves it by (globalId / chart code).
  static Future<Map<String, dynamic>> buildPayload(
    AppDatabase db, {
    required bool isReceipt,
    required bool transfer,
    required String globalId,
    required double amount,
    required String category,
    double discount = 0,
    String? description,
    int? partyId,
    int? safeId,
    int? treasuryAccountId,
    int? beneficiaryAccountId,
    int? costCenterId,
    int? branchId,
    int? userId,
    String? paperType,
    int? bookId,
    int? bookNumber,
    int? currencyId,
    double? exchangeRate,
    double? foreignAmount,
    String? reason,
  }) async {
    Party? party;
    if (partyId != null && partyId > 0) {
      party = await (db.select(db.parties)
            ..where((p) => p.id.equals(partyId))
            ..limit(1))
          .getSingleOrNull();
    }
    Safe? safe;
    if (safeId != null) {
      safe = await (db.select(db.safes)
            ..where((s) => s.id.equals(safeId))
            ..limit(1))
          .getSingleOrNull();
    }
    final currency = currencyId == null
        ? null
        : await (db.select(db.currencies)
              ..where((c) => c.id.equals(currencyId)))
            .getSingleOrNull();
    String? bookGlobalId;
    if (bookId != null) {
      final row = await db.customSelect(
        'SELECT global_id FROM voucher_books WHERE id = ?',
        variables: [Variable<int>(bookId)],
      ).getSingleOrNull();
      bookGlobalId = row?.data['global_id'] as String?;
    }
    return {
      'kind': isReceipt ? 'receipt' : 'payment',
      'mode': transfer ? 'transfer' : 'standard',
      'globalId': globalId,
      'amount': amount,
      'discount': discount,
      'category': category,
      'description': description,
      'partyId': partyId,
      'partyGlobalId': ?party?.globalId,
      'partyName': ?party?.name,
      'safeId': safeId,
      'safeGlobalId': ?safe?.globalId,
      'treasuryAccount': await _account(db, treasuryAccountId),
      'beneficiaryAccount': await _account(db, beneficiaryAccountId),
      'costCenterId': costCenterId,
      'branchId': branchId,
      'userId': userId,
      'paperType': paperType,
      'bookId': bookId,
      'bookGlobalId': bookGlobalId,
      'bookNumber': bookNumber,
      'currencyId': currencyId,
      'currencyCode': ?currency?.code,
      'exchangeRate': exchangeRate,
      'foreignAmount': foreignAmount,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    };
  }

  static Future<bool> _isBank(AppDatabase db, int? safeId) async {
    if (safeId == null) return false;
    final safe = await db.getSafeById(safeId);
    return safe != null && safe.safeType != 'cash';
  }

  static Future<Map<String, dynamic>?> _account(AppDatabase db, int? id) async {
    if (id == null) return null;
    final a = await (db.select(db.accounts)
          ..where((x) => x.id.equals(id))
          ..limit(1))
        .getSingleOrNull();
    return {'id': id, 'code': a?.code, 'globalId': a?.globalId};
  }

  /// Spec 136 ISS-26 (#4) — نفسُ صفِّ الذاكرة الذي يكتبه `createReceipt`:
  /// سندُ قبضٍ نقديٌّ بطرفٍ يظهر في كشف العميل فوراً، والصفُّ العائدُ من
  /// الخادم يُدمَج عليه بنفس `globalId`. لا رصيدَ ولا قيدَ هنا.
  static Future<void> _cacheCashReceipt(
    AppDatabase db,
    Map<String, dynamic> payload, {
    required int? partyId,
    required int? safeId,
  }) async {
    final gid = payload['globalId'] as String;
    // الويب: قاعدة القراءة بعيدة وللقراءة فقط — لا صفَّ كاش محلياً.
    if (WriteRouter.isWebClient) return;
    if (payload['kind'] != 'receipt' ||
        payload['mode'] != 'standard' ||
        payload['paperType'] != null ||
        partyId == null ||
        safeId == null) {
      return;
    }
    try {
      final dup = await (db.select(db.safeTransactions)
            ..where((t) => t.globalId.equals(gid))
            ..limit(1))
          .getSingleOrNull();
      if (dup != null) return;
      final safe = await (db.select(db.safes)
            ..where((s) => s.id.equals(safeId))
            ..limit(1))
          .getSingleOrNull();
      final amount = (payload['amount'] as num).toDouble();
      await db.into(db.safeTransactions).insert(
            SafeTransactionsCompanion.insert(
              voucherNumber:
                  'CACHE-${gid.length >= 12 ? gid.substring(0, 12) : gid}',
              safeId: safeId,
              transactionType: 'receipt',
              category: payload['category'] as String,
              amount: amount,
              discount: Value((payload['discount'] as num? ?? 0).toDouble()),
              balanceAfter: (safe?.balance ?? 0) + amount,
              partyId: Value(partyId),
              description: Value(payload['description'] as String?),
              costCenterId: Value(payload['costCenterId'] as int?),
              globalId: Value(gid),
            ),
          );
    } catch (e) {
      debugPrint('[ClientInterceptor] voucher cache row failed: $e');
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// سند القبض بشيك (P4-ج) — طلبٌ واحدٌ إلى المضيف يكتب السندَ والأوراقَ والخصمَ
// في معاملةٍ واحدة (`POST /api/vouchers/cheque-receipt`).
//
// عقدُه يختلف عن [ClientVoucherInterceptor.submit] عمداً:
//  • **لا صفَّ في الصندوق الصادر**: الكتابةُ على المضيف فقط. فانقطاعُ الاتصال
//    يُرفَض بـ[kChequeReceiptNeedsServerMessage] ولا يُصفُّ ولا يُكتَب محلّياً
//    (كان المسارُ القديم يكتب السندَ محلّياً ويصفّ نسخةً، ثمّ يصفّ الأوراقَ
//    طلباً طلباً — نصفُ مسارٍ بلا ذرّيّة).
//  • رفضُ المضيف (4xx) يُرمى برسالته الحقيقيّة؛ إعادةُ المحاولة آمنةٌ لأنّ
//    المضيف يعيد السندَ القائمَ لنفس `globalId`.
// ═══════════════════════════════════════════════════════════════════════════
class ClientChequeReceiptInterceptor {
  ClientChequeReceiptInterceptor._();

  /// `null` حين لا تُعترَض الكتابة (مضيف/مستقلّ): المنادي يكتب محلّياً.
  static Future<ChequeReceiptResult?> submit(ChequeReceiptRequest r) async {
    if (!SyncInterceptor.isClientMode) return null;
    final db = _CwiCoreSupport.database;
    if (db == null) throw StateError('ClientWriteInterceptor not initialized');
    await db.refuseCashCustomer(r.partyId, CashCustomerRefusal.cheque);
    final payload = await buildPayload(db, r);
    final early = await ClientAllocationWire.refusalBeforeInvoice(
        db, payload['allocations']);
    if (early != null) {
      throw ChequeReceiptException(early,
          code: 'cheque_receipt_before_invoice');
    }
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
          'cheque_receipts',
          'insert',
          payload,
          key,
          () => ClientWriteInterceptor._proxy
              .submitChequeReceipt(payload, idempotencyKey: key));
      _CwiCoreSupport._refreshAfterWrite();
      return ChequeReceiptResult(
        voucherId: (body['serverId'] as num?)?.toInt() ?? 0,
        voucherNumber: body['voucherNumber'] as String? ?? '',
        paperIds: [
          for (final id in (body['paperIds'] as List? ?? const []))
            (id as num).toInt(),
        ],
        duplicate: body['duplicate'] == true,
        allocation:
            VoucherAllocationReply.read(body, allocatedTotal(r.allocations)),
      );
    } catch (error) {
      _CwiCoreSupport.throwIfCashCustomer(error);
      final rejection = serverRejectionOf(error);
      if (rejection != null) {
        throw ChequeReceiptException(rejection.message,
            code: rejection.code ?? 'cheque_receipt_rejected');
      }
      if (_CwiCoreSupport._isNetworkException(error)) {
        throw const ChequeReceiptException(kChequeReceiptNeedsServerMessage,
            code: 'cheque_receipt_offline');
      }
      rethrow;
    }
  }

  /// الحمولةُ من قاعدة **العميل**: كلُّ معرّفٍ محلّيّ يسافر مع هويّته التي
  /// يحلّه بها المضيف (`globalId` أو رمز الحساب).
  static Future<Map<String, dynamic>> buildPayload(
      AppDatabase db, ChequeReceiptRequest r) async {
    Future<Party?> party(int? id) async => id == null || id <= 0
        ? null
        : (db.select(db.parties)
              ..where((p) => p.id.equals(id))
              ..limit(1))
            .getSingleOrNull();
    Safe? safe;
    if (r.safeId != null) {
      safe = await (db.select(db.safes)
            ..where((s) => s.id.equals(r.safeId!))
            ..limit(1))
          .getSingleOrNull();
    }
    final voucherParty = await party(r.partyId);
    final lineParties = <int?, Party?>{
      for (final id in {for (final l in r.lines) l.partyId})
        id: await party(id),
    };
    return {
      'globalId': r.globalId,
      'amount': r.amount,
      'discount': r.discount,
      'category': r.category,
      'description': r.description,
      'partyId': r.partyId,
      'partyGlobalId': ?voucherParty?.globalId,
      'partyName': ?voucherParty?.name,
      'safeId': r.safeId,
      'safeGlobalId': ?safe?.globalId,
      'beneficiaryAccount':
          await ClientVoucherInterceptor._account(db, r.linkedAccountId),
      'costCenterId': r.costCenterId,
      'branchId': r.operatingBranchId,
      'userId': r.userId,
      'currencyId': r.currencyId,
      'exchangeRate': r.paymentRate,
      'foreignAmount': r.foreignAmount,
      if (r.allocations.isNotEmpty)
        'allocations': await ClientAllocationWire.rows(db, r.allocations),
      'cheques': [
        for (final l in r.lines)
          {
            'paperNumber': l.number,
            'amount': l.amount,
            'dueDate': l.dueDate.toIso8601String(),
            'issueDate': l.issueDate.toIso8601String(),
            'bankName': l.bankName,
            'notes': l.notes,
            'globalId': l.globalId,
            'partyId': l.partyId,
            'partyGlobalId': ?lineParties[l.partyId]?.globalId,
            'partyName': ?lineParties[l.partyId]?.name,
          },
      ],
    };
  }
}
