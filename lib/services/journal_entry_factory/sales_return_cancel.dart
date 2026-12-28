part of '../journal_entry_factory.dart';
// ignore_for_file: avoid_dynamic_calls

extension JournalEntryFactorySalesReturnCancel on JournalEntryFactory {
  // ═══════════════════════════════════════════════════════════════════════
  // REVERSAL JE
  // ═══════════════════════════════════════════════════════════════════════

  /// Reverse accounting entries when a return is cancelled
  Future<void> reverseReturnAccountingEntry({
    required int invoiceId,
    required String invNumber,
  }) async {
    await _accountingRepo.reverseReturnAccountingEntry(
      invoiceId: invoiceId,
      invNumber: invNumber,
    );
  }

  /// Generically reverse any accounting transaction
  Future<void> reverseTransaction({
    required String referenceType,
    required int referenceId,
    required String descriptionPrefix,
    required String newReferenceType,
  }) async {
    await _accountingRepo.reverseTransaction(
      referenceType: referenceType,
      referenceId: referenceId,
      descriptionPrefix: descriptionPrefix,
      newReferenceType: newReferenceType,
    );
  }

  /// F-02 fix (MJE-1 / MJE-2): reverse a single journal entry by its own
  /// primary key — see [reverseTransaction] above for the bug this avoids.
  /// Returns the new reversal JE id, or 0 if nothing was reversed.
  Future<int> reverseJournalEntryById({
    required int entryId,
    String? descriptionPrefix,
  }) {
    return _accountingRepo.reverseJournalEntryById(
      entryId: entryId,
      descriptionPrefix: descriptionPrefix,
    );
  }

  /// Cancel a return - reverse all operations (Stock, Safe, Accounting, AR).
  ///
  /// The latest live return document of [invoice] is cancelled alone; without
  /// one, everything the returns screen wrote on [invoice] is. Only what no
  /// earlier cancellation took back is reversed.
  Future<void> cancelSalesReturn({
    required SalesInvoiceData invoice,
    required int userId,
    required String userName,
    String? reason,
  }) async {
    requireHostForReturnCancel();
    await ReturnInvoiceLock.run(
      invoice.id,
      () => _accountingRepo.runInTransaction(
        () => _cancelSalesReturn(invoice.id, userId, userName, reason?.trim()),
      ),
    );
  }

  Future<void> _cancelSalesReturn(
    int invoiceId,
    int userId,
    String userName,
    String? reason,
  ) async {
    final invoice = await _accountingRepo.lockInvoiceForReturnCancel(invoiceId);
    if (invoice == null) throw StateError('الفاتورة غير موجودة.');
    final documents =
        await _accountingRepo.getLinkedSalesReturnDocuments(invoice);
    final event = documents.isEmpty
        ? invoice
        : documents.reduce(
            (latest, candidate) =>
                candidate.id > latest.id ? candidate : latest,
          );
    final live = await _accountingRepo.liveSalesReturn(event);
    if (documents.isEmpty &&
        live.isEmpty &&
        invoice.status != 'partial_return' &&
        invoice.status != 'returned') {
      throw StateError('لا يوجد مرتجع حي لإلغائه.');
    }

    // The write-off of a damaged return comes back first: its goods never
    // reached the shelf, so the return alone may exceed what is there.
    await _accountingRepo.undoReturnWriteOff(
      event.id,
      notes: 'إلغاء إتلاف مرتجع فاتورة ${event.invoiceNumber}',
      userId: userId,
    );
    await _accountingRepo.undoReturnStock(
      live.movements,
      notes: 'إلغاء مرتجع فاتورة ${event.invoiceNumber}',
      userId: userId,
    );

    for (final refund in live.refunds) {
      final safe = await _treasuryRepo.getSafeByIdRaw(refund.safeId);
      if (safe == null) continue;
      // ⚠️ لا كتابةَ رصيدٍ هنا: `createSafeTransaction('receipt')` يزيده بنفسه،
      // و`balanceAfter` لقطةٌ. كتابتُه أيضاً تضيف المبلغَ مرّتين.
      await _treasuryRepo.createSafeTransaction(
        voucherNumber:
            'CAN-RET${DateTime.now().year}${event.id.toString().padLeft(6, '0')}',
        safeId: safe.id,
        transactionType: 'receipt',
        category: 'return_cancel',
        amount: refund.amount,
        balanceAfter: safe.balance + refund.amount,
        referenceType: 'return_cancel',
        referenceId: event.id,
        description: 'إلغاء مرتجع فاتورة ${event.invoiceNumber}',
        userId: userId,
      );
    }

    await _restoreReturnedReceivable(invoice, live.entries);
    await reverseReturnAccountingEntry(
      invoiceId: event.id,
      invNumber: event.invoiceNumber,
    );

    var stillReturned = false;
    if (documents.isNotEmpty) {
      await _accountingRepo.voidSalesReturnDocument(event.id, userId);
      stillReturned = documents.length > 1 ||
          !(await _accountingRepo.liveSalesReturn(invoice)).isEmpty;
    }
    await _accountingRepo.updateEntityStatus(
      'sales_invoices',
      invoice.id,
      stillReturned ? 'partial_return' : 'completed',
    );

    await _auditRepo.logActivity(
      userId: userId,
      userName: userName,
      action: 'cancel_return',
      entityType: 'invoice',
      entityId: invoice.id,
      description: reason == null || reason.isEmpty
          ? 'إلغاء مرتجع فاتورة ${invoice.invoiceNumber}'
          : 'إلغاء مرتجع فاتورة ${invoice.invoiceNumber} — السبب: $reason',
    );
  }

  /// What [entries] took off the customer's balance goes back on it. The
  /// account is resolved via its purpose, to honour the user's mapping.
  Future<void> _restoreReturnedReceivable(
    SalesInvoiceData invoice,
    List<JournalEntryData> entries,
  ) async {
    final customerId = invoice.customerId;
    if (customerId == null) return;
    final receivables =
        await _accountingRepo.getAccountByPurpose('receivables');
    if (receivables == null) return;
    for (final entry in entries) {
      final lines =
          await _accountingRepo.getJournalEntryLinesWithAccounts(entry.id);
      for (final line in lines) {
        final code = line['account_code'] as String?;
        if (code != null &&
            code.startsWith(receivables.code) &&
            (line['credit'] ?? 0) > 0) {
          await _partiesRepo.adjustPartyBalance(
            customerId,
            (line['credit'] as num).toDouble(),
          );
        }
      }
    }
  }
}