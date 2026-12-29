part of 'api_purchase_handler.dart';

extension _ApiPurchaseHandlerHelpers on ApiPurchaseHandler {
  /// ح12: the replay record is written inside the return's own transaction,
  /// behind a lock on the invoice, so two requests arriving together post once
  /// (and two different returns validate one after the other).
  /// `false` = this return is already saved.
  Future<bool> _claimPurchaseReturn(String? gid, int invoiceId) async {
    if (db.isPostgres) {
      await db.customSelect(
          'SELECT id FROM purchase_invoices WHERE id = ? FOR UPDATE',
          variables: [Variable<int>(invoiceId)]).getSingleOrNull();
    }
    if (gid == null || gid.isEmpty) return true;
    final saved = await (db.select(db.processedMessages)
          ..where((m) => m.idempotencyKey.equals(gid))
          ..limit(1))
        .getSingleOrNull();
    if (saved != null) return false;
    await db.into(db.processedMessages).insert(
          ProcessedMessagesCompanion.insert(
            idempotencyKey: gid,
            responsePayload: '{"success":true,"serverId":$invoiceId}',
            actionType: const Value('purchase_return'),
          ),
        );
    return true;
  }
  /// The answer when saving [gid] failed because another request saved it
  /// first: the original if it is the same purchase, 409 if it is not, and
  /// `null` when nothing holds [gid] (the failure stands).
  Future<Response?> _purchaseAfterRace(String? gid, int supplierId,
      int warehouseId, List<PurchaseInvoiceItemsCompanion> sent) async {
    if (gid == null || gid.isEmpty) return null;
    final row = await (db.select(db.purchaseInvoices)
          ..where((p) => p.globalId.equals(gid))
          ..limit(1))
        .getSingleOrNull();
    if (row == null) return null;
    String key(int product, double quantity, double unitCost) =>
        '$product:${quantity.toStringAsFixed(3)}:${unitCost.toStringAsFixed(3)}';
    final wanted = [
      for (final i in sent)
        key(i.productId.value, i.quantity.value, i.unitCost.value),
    ]..sort();
    final stored = [
      for (final i in await db.getPurchaseInvoiceItems(row.id))
        key(i.productId, i.quantity, i.unitCost),
    ]..sort();
    if (row.supplierId == supplierId &&
        row.warehouseId == warehouseId &&
        wanted.join('|') == stored.join('|')) {
      return jsonResponse(
          {'success': true, 'serverId': row.id, 'duplicate': true});
    }
    return jsonResponse({
      'error': 'globalId_conflict: المعرّف مستعمَل للفاتورة '
          '${row.invoiceNumber} بمحتوى مختلف — لم يُحفظ شيء.',
      'conflictWithGlobalId': gid,
    }, statusCode: 409);
  }
  /// RET-1: what the supplier gives back in cash for a return: the safe and its
  /// row, not `parties.balance`. The return's entry debits cash alone here, and
  /// `createSafeTransaction` would lower the supplier's balance once more.
  Future<void> _receiveSupplierRefund(
      PurchaseInvoiceData invoice, String voucher, double amount) async {
    if (amount <= 0) return;
    final safe = await db.getDefaultSafeByType(
        isBankPaymentMethod(invoice.paymentMethod) ? 'bank' : 'cash');
    if (safe == null) return;
    await db.accountingDao
        .validateFinancialPeriod(DateTime.now(), operation: 'حركة خزينة');
    await db.adjustSafeBalance(safe.id, amount);
    await db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
          voucherNumber: voucher,
          safeId: safe.id,
          transactionType: 'receipt',
          category: 'purchase_return',
          amount: amount,
          balanceAfter: safe.balance + amount,
          referenceType: const Value('purchase_return'),
          referenceId: Value(invoice.id),
          partyId: Value(invoice.supplierId),
          description: Value(
              'استرداد نقدي مرتجع مشتريات فاتورة ${invoice.invoiceNumber}'),
        ));
  }

  /// RET-1: 409 with a code, so the outbox does not take it for a duplicate.
  Response _hasReturnResponse(PurchaseHasReturnException e) => jsonResponse(
      {'error': e.message, 'code': kPurchaseHasReturnCode},
      statusCode: 409);

  /// AR-1: a payment above what is still open is a 422 the client drops; any
  /// other failure of [ApiPurchaseHandler.postPurchasePayment] is logged.
  Response _purchasePaymentFailure(Object e, StackTrace st) {
    final rejection = salesPaymentRejectionFor(e, supplier: true);
    if (rejection != null) return rejection;
    debugPrint('[API] postPurchasePayment error: $e\n$st');
    final stackLines = st.toString().split('\n').take(10).join(' | ');
    unawaited(DiagnosticLogger.log('API-PURCHASE-PAYMENT',
        '❌ error: $e\nstack: $stackLines'));
    return ApiErrors.fail(e, 'Failed to record purchase payment', st: st);
  }

  /// The totals check of an edit, leaving [items] with the server's figures and
  /// with every cost the client only repeated at the exact one the invoice holds
  /// ([PurchaseCostPolicy.keepStoredCosts]).
  ///
  /// The client's totals may follow that cost or the rounded one it was shown;
  /// both are accepted, and a payment of the whole rounded total stays whole.
  Future<({Response? bad, double paid})> _settleEdit(
      Request request,
      int invoiceId,
      Map<String, dynamic> data,
      List<dynamic> rawItems,
      List<PurchaseInvoiceItemsCompanion> items) async {
    final costs = await PurchaseCostPolicy(db).keepStoredCosts(
      ApiUserCtx.userIdOf(request),
      [
        for (final i in items)
          (
            productId: i.productId.value,
            quantity: i.quantity.value,
            unitCost: i.unitCost.value,
          ),
      ],
      invoiceId: invoiceId,
      priced: _statesTotals(data, rawItems),
    );
    List<PurchaseInvoiceItemsCompanion> atKeptCosts(
            List<PurchaseInvoiceItemsCompanion> lines) =>
        [
          for (final (n, i) in lines.indexed)
            i.copyWith(unitCost: Value(costs[n])),
        ];
    final raw = [for (final m in rawItems) m as Map<String, dynamic>];
    final sent = await deriveServerPurchaseTotals(db,
        data: data, rawItems: raw, items: items);
    final kept = await deriveServerPurchaseTotals(db,
        data: data, rawItems: raw, items: atKeptCosts(items));
    final paid = parseDoubleNullable(data['paid']) ?? 0;
    if (sent.mismatch.isNotEmpty && kept.mismatch.isNotEmpty) {
      return (bad: purchaseTotalsMismatchResponse(sent), paid: paid);
    }
    final settled =
        kept.mismatch.isEmpty ? kept.items : atKeptCosts(sent.items);
    items
      ..clear()
      ..addAll(settled);
    return (
      bad: null,
      paid: sent.total != kept.total && FinancialUtils.round(paid) == sent.total
          ? kept.total
          : paid,
    );
  }

  /// Did the client say what its lines add up to?
  bool _statesTotals(Map<String, dynamic> data, List<dynamic> rawItems) =>
      data['total'] != null ||
      rawItems.any((m) => (m as Map<String, dynamic>)['total'] != null);

  /// The lines of an edit as the engine's no-change check reads them. A client
  /// that sent a total meant that price; one that sent none may only be echoing
  /// the unit cost it was shown, so the total the server filled in is left out
  /// and the check can tell the two apart.
  List<PurchaseInvoiceItemsCompanion> _editLines(Map<String, dynamic> data,
          List<dynamic> rawItems, List<PurchaseInvoiceItemsCompanion> items) =>
      _statesTotals(data, rawItems)
          ? items
          : [for (final i in items) i.copyWith(total: const Value.absent())];

  /// Resolve a client-provided userId to a valid server userId.
  /// Primary: exact ID match. Fallback: username lookup (handles client/server
  /// auto-increment divergence when user was created in client mode).
  /// Resolve client-provided user ID to server-side ID with admin fallback.
  /// See `api_sales_handler.dart::_resolveUserId` for the full rationale —
  /// the short version: NEVER throw, always preserve the incoming record by
  /// attributing to admin as a last resort.
  Future<int> _resolveUserId(int clientUserId, {String? fallbackUsername}) async {
    final existing = await (db.select(db.users)
          ..where((u) => u.id.equals(clientUserId)))
        .getSingleOrNull();
    if (existing != null) return clientUserId;

    if (fallbackUsername != null && fallbackUsername.isNotEmpty) {
      final byUsername = await (db.select(db.users)
            ..where((u) => u.username.equals(fallbackUsername)))
          .getSingleOrNull();
      if (byUsername != null) {
        debugPrint('[API] _resolveUserId: ID $clientUserId not found — '
            'fell back to username "$fallbackUsername" → server ID ${byUsername.id}');
        return byUsername.id;
      }
    }

    final admin = await (db.select(db.users)
          ..where((u) => u.username.equals('admin') & u.isActive.equals(true))
          ..limit(1))
        .getSingleOrNull();
    if (admin != null) {
      debugPrint('[API] ⚠ _resolveUserId: clientUserId=$clientUserId '
          '(username="$fallbackUsername") not found — attributing to admin '
          '(id=${admin.id}) to preserve data');
      return admin.id;
    }

    throw Exception('No valid user on server — cannot persist record. '
        'clientUserId=$clientUserId fallbackUsername=$fallbackUsername');
  }

  /// Resolve a nullable userId — returns null if input is null.
  Future<int?> _resolveUserIdNullable(int? clientUserId, {String? fallbackUsername}) async {
    if (clientUserId == null) return null;
    return _resolveUserId(clientUserId, fallbackUsername: fallbackUsername);
  }

  /// Resolve client warehouse IDs and enforce declared-branch ownership.
  Future<int> _resolveWarehouseId(
    int clientWarehouseId, {
    int? branchId,
  }) async {
    final existing =
        await (db.select(db.warehouses)
              ..where((warehouse) => warehouse.id.equals(clientWarehouseId)))
            .getSingleOrNull();
    if (existing == null) {
      throw Exception(
        'Strict Mapping Violation: Warehouse ID $clientWarehouseId not found on server.',
      );
    }
    // L4 (2026-04-28): enforce declared-branch ownership to prevent cross-branch writes.
    if (branchId != null &&
        existing.branchId != null &&
        existing.branchId != branchId) {
      throw Exception(
        'Authorization Error: warehouse $clientWarehouseId belongs to branch '
        '${existing.branchId} but client declared branch $branchId. '
        'Cross-branch operation denied.',
      );
    }
    return clientWarehouseId;
  }

  /// رقم فاتورة المورد (مقصوصاً) وهل سبق استخدامه لنفس المورد؛ عند التعديل
  /// تُستثنى الفاتورة نفسها. التكرار تنبيهٌ لا منع.
  Future<({String? number, bool dup})> _supplierRef(
    Map<String, dynamic> data,
    int supplierId, [
    int? excludeInvoiceId,
  ]) async {
    final number = (data['supplierInvoiceNumber'] as String?)?.trim();
    if (number == null || number.isEmpty) return (number: number, dup: false);
    final rows =
        await (db.select(db.purchaseInvoices)
              ..where(
                (p) =>
                    p.supplierId.equals(supplierId) &
                    p.supplierInvoiceNumber.equals(number) &
                    p.isDeleted.equals(false),
              )
              ..limit(2))
            .get();
    return (number: number, dup: rows.any((p) => p.id != excludeInvoiceId));
  }

  /// حقول الاستجابة المشتركة: الرقم الداخلي ورقم فاتورة المورد وعلم التكرار.
  Future<Map<String, Object?>> _supplierRefFields(int id, bool dup) async {
    final inv = await db.getPurchaseInvoiceById(id);
    return {
      'invoiceNumber': inv?.invoiceNumber,
      'supplierInvoiceNumber': inv?.supplierInvoiceNumber,
      'duplicateSupplierInvoiceNumber': dup,
    };
  }
}
