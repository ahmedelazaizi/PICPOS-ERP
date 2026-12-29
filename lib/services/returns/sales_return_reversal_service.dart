// «عكس مرتجع مبيعات مرحَّل» — نواةُ الدفعة 2 (الشكل أ: مرتجعُ استمارة/مسودة بلا
// مستند). معاملةٌ واحدةٌ ذرّيةٌ تحت `ReturnInvoiceLock`: قيدٌ عكسيٌّ R1 مرآةٌ
// حرفيّة، وقيدُ طرفٍ نقديٍّ R2 (ج أو د)، وحركةُ `return_cancel` بالتكلفة
// التاريخية، وسجلٌّ رقابيّ. لا حذفَ ولا تعديلَ لقيدٍ مرحَّل.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;

import '../../core/constants/stock_movement_types.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/database/daos/sales_return_leg_posting.dart';
import '../../data/database/daos/sales_return_value_cap.dart';
import '../../data/database/database.dart';
import '../../data/database/permission_grant_mode.dart';
import '../../domain/entities/accounting_entities.dart' show JournalLine;
import '../../domain/models/return_reversal_request.dart';
import 'return_cancel_host_only.dart';
import 'sales_return_reversal_cash.dart';
import 'sales_return_reversal_target.dart';

class SalesReturnReversalService {
  SalesReturnReversalService(this._db, {this.debugAfterStockWrite});
  final AppDatabase _db;

  /// نقطةُ حقنٍ للاختبار فقط: تُستدعى بعد كتابة المخزون وقبل أيّ كتابةٍ تليها.
  final Future<void> Function()? debugAfterStockWrite;

  Future<ReturnReversalResult> reverse(ReturnReversalRequest r) async {
    requireHostForReturnCancel();
    if (r.reason.trim().length < ReturnReversalRequest.minReasonLength) {
      throw const ReturnReversalException('سبب العكس إلزامي');
    }
    if (r.executedBy == r.approvedBy) {
      throw const ReturnReversalException('لا يعتمد المنفِّذُ عمليتَه بنفسه');
    }
    return ReturnInvoiceLock.run(
      r.originalInvoiceId,
      () => _db.transaction(() => _run(r)),
    );
  }

  Future<void> _requireCode(int userId, String code, String who) async {
    if (!await _db.userHasUnconditionalPermission(userId, code)) {
      throw ReturnReversalException('$who لا يملك الصلاحية المطلوبة');
    }
  }

  Future<ReturnReversalResult> _run(ReturnReversalRequest r) async {
    await _requireCode(
        r.executedBy, PermissionCodes.salesReturnDelete, 'المنفِّذ');
    await _requireCode(
        r.approvedBy, PermissionCodes.accountingJournalApprove, 'المعتمِد');
    if (_db.isPostgres) {
      await _db.customSelect('SELECT id FROM sales_invoices WHERE id = ? FOR UPDATE',
          variables: [Variable<int>(r.originalInvoiceId)]).get();
    }
    final original = await _db.getSalesInvoiceById(r.originalInvoiceId);
    if (original == null) {
      throw const ReturnReversalException('الفاتورة الأصلية غير موجودة');
    }
    final voucher = r.returnVoucher.trim();
    final phoneDoc = await (_db.select(_db.salesInvoices)
          ..where((s) =>
              s.invoiceNumber.equals(voucher) & s.saleType.equals('return'))
          ..limit(1))
        .getSingleOrNull();
    if (phoneDoc != null) {
      throw const ReturnReversalUnsupportedException(
          'عكس مرتجع الهاتف (مستند مرتجع) غير مدعوم بعد');
    }
    final target = await resolveReturnReversalTarget(_db, original, voucher);
    final gid = target.entry.globalId!;
    for (final suffix in const ['-rev', '-revcash']) {
      final done = await (_db.select(_db.journalEntries)
            ..where((e) => e.globalId.equals('$gid$suffix'))
            ..limit(1))
          .getSingleOrNull();
      if (done != null) {
        throw ReturnAlreadyReversedException(
            'المرتجع $voucher معكوسٌ سابقاً');
      }
    }
    final plan = await planReversalCash(_db, r, target);
    final tag = '$voucher|${target.entry.entryNumber}'
        '${plan.shiftEntryNumber == null ? '' : '|${plan.shiftEntryNumber}'}';
    final why = r.reason.trim();

    final mirrorId = await _postEntry(
      r,
      target,
      gid: '$gid-rev',
      reference: tag,
      description: 'عكس مرتجع $voucher (قيد ${target.entry.entryNumber}) — السبب: $why',
      lines: [
        for (final l in target.lines)
          JournalLine(
            accountId: l.accountId,
            debit: l.credit,
            credit: l.debit,
            description: 'عكس: ${l.description ?? ''}',
            costCenterId: l.costCenterId,
          ),
      ],
    );

    final movementIds = <int>[];
    await _reverseWriteOff(r, target, voucher, tag, movementIds);
    for (final m in target.movements) {
      movementIds.add(await _reverseMovement(r, original, voucher, gid, m));
    }
    if (target.movements.any((m) =>
            m.movementType == stockMovementSaleAutoDepleteReturn) &&
        (await _losses(original.id)).isEmpty) {
      await _db.reopenUnreturnedConsumption(original.id);
    }
    await debugAfterStockWrite?.call();

    final cashId = await _postEntry(
      r,
      target,
      gid: '$gid-revcash',
      reference: tag,
      description: '${plan.label} — مرتجع $voucher — السبب: $why',
      lines: [
        JournalLine(
            accountId: plan.debitAccountId,
            debit: plan.amount,
            description: plan.label),
        JournalLine(
            accountId: plan.creditAccountId,
            credit: plan.amount,
            description: 'عكس صرف مرتجع $voucher'),
      ],
    );

    await _restoreOnAccount(original, voucher);
    await _db.recordCancelledSalesReturns(original.id);

    final net = await _db.getStandaloneReturnedNetByProduct(original.id);
    if (net.values.any((q) => q < -0.0005)) {
      throw const ReturnReversalException('العكس يتجاوز كمية المرتجع المسجَّلة');
    }
    final logId = await _log(
        r, original, target, plan, mirrorId, cashId, movementIds, voucher);
    return ReturnReversalResult(
      mirrorEntryId: mirrorId,
      cashEntryId: cashId,
      movementIds: movementIds,
      activityLogId: logId,
      amount: plan.amount,
    );
  }

  /// التالفُ لم يصل الرفّ: هدرُه يعود قبل سحب المرتجع، ومعه قيدُ إتلافه.
  Future<void> _reverseWriteOff(ReturnReversalRequest r, ReturnReversalTarget t,
      String voucher, String reference, List<int> movementIds) async {
    for (final m in t.wasted) {
      final id = await _db.undoReturnMovement(m,
          type: 'waste',
          userId: r.executedBy,
          notes: 'عكس إتلاف مرتجع $voucher — السبب: ${r.reason.trim()}');
      if (id != null) movementIds.add(id);
    }
    final loss = t.lossEntry;
    if (loss == null) return;
    final lines = await (_db.select(_db.journalEntryLines)
          ..where((l) => l.entryId.equals(loss.id)))
        .get();
    await _postEntry(
      r,
      t,
      source: loss,
      gid: '${loss.globalId ?? 'return-loss-${loss.id}'}-rev',
      reference: reference,
      description: 'عكس إتلاف مرتجع $voucher (قيد ${loss.entryNumber})',
      lines: [
        for (final l in lines)
          JournalLine(
            accountId: l.accountId,
            debit: l.credit,
            credit: l.debit,
            description: 'عكس: ${l.description ?? ''}',
            costCenterId: l.costCenterId,
          ),
      ],
    );
    // الوجباتُ التالفةُ لا يقول أيُّ سطرٍ لأيِّ سند؛ فمع تالفٍ آخر يبقى الاستهلاكُ مغلقاً.
    if ((await _losses(r.originalInvoiceId)).length == 1) {
      await _db.reopenUnreturnedConsumption(r.originalInvoiceId);
    }
  }

  Future<List<JournalEntryData>> _losses(int invoiceId) =>
      (_db.select(_db.journalEntries)
            ..where((e) =>
                e.referenceType.equals('sales_return_damaged') &
                e.referenceId.equals(invoiceId) &
                e.isDeleted.equals(false)))
          .get();

  /// ما نزل من المرتجع عن حساب العميل يعود عليه: R1 يعيده في الأستاذ وحدَه.
  Future<void> _restoreOnAccount(SalesInvoiceData original, String voucher) async {
    final customerId = original.customerId;
    if (customerId == null) return;
    final settled = await (_db.select(_db.safeTransactions)
          ..where((t) =>
              t.voucherNumber.equals(voucher) &
              t.referenceType.equals('sales_return') &
              t.referenceId.equals(original.id) &
              t.category.equals('sales_return_balance') &
              t.deletedAt.isNull()))
        .get();
    for (final t in settled) {
      await _db.adjustPartyBalance(customerId, t.amount);
    }
  }

  /// [source]: القيدُ المعكوس، والافتراضيُّ قيدُ المرتجع.
  Future<int> _postEntry(
    ReturnReversalRequest r,
    ReturnReversalTarget t, {
    JournalEntryData? source,
    required String gid,
    required String reference,
    required String description,
    required List<JournalLine> lines,
  }) async {
    final id = await _db.createJournalEntry(
      description: description,
      date: DateTime.now(),
      lines: lines,
      referenceType: 'reversal',
      referenceId: (source ?? t.entry).id,
      isAutoPosted: false,
      costCenterId: (source ?? t.entry).costCenterId,
      branchId: (source ?? t.entry).branchId,
      globalId: gid,
      createdBy: r.executedBy,
      reference: reference.length > 100 ? reference.substring(0, 100) : reference,
    );
    await _db.customUpdate(
      'UPDATE journal_entries SET approved_by = ?, approved_at = ? WHERE id = ?',
      variables: [
        Variable.withInt(r.approvedBy),
        Variable.withInt(DateTime.now().millisecondsSinceEpoch),
        Variable.withInt(id),
      ],
      updates: {_db.journalEntries},
    );
    return id;
  }

  /// حركةُ `return_cancel` بتكلفة الحركة الأصلية، و`reference_id` = الأصل (لا
  /// الحدث) فيبقى حدُّ الكمية الموحَّد صحيحاً. لا قيدَ تسويةٍ إضافياً: أثرُه
  /// المالي في ساق المخزون من R1 وحدَها.
  Future<int> _reverseMovement(
    ReturnReversalRequest r,
    SalesInvoiceData original,
    String voucher,
    String entryGid,
    StockMovement m,
  ) async {
    final eventGid = '${m.globalId ?? '$entryGid-mv${m.id}'}-rev';
    await _db.adjustStock(
      productId: m.productId,
      warehouseId: m.warehouseId,
      quantity: -m.quantity.abs(),
      type: _db.undoneMovementType(m),
      referenceType: 'return_cancel',
      referenceId: original.id,
      unitCost: m.unitCost,
      userId: r.executedBy,
      notes: 'عكس مرتجع $voucher — السبب: ${r.reason.trim()}',
      adjustmentEventGid: eventGid,
      postAdjustmentJournal: false,
    );
    final row = await (_db.select(_db.stockMovements)
          ..where((x) => x.globalId.equals(eventGid)))
        .getSingle();
    if (m.globalId != null) {
      await (_db.update(_db.stockMovements)..where((x) => x.id.equals(row.id)))
          .write(StockMovementsCompanion(
              sourceLineGlobalId: Value(m.sourceLineGlobalId),
              reversesMovementGlobalId: Value(m.globalId)));
    }
    return row.id;
  }

  Future<int> _log(
    ReturnReversalRequest r,
    SalesInvoiceData original,
    ReturnReversalTarget t,
    ReversalCashPlan plan,
    int mirrorId,
    int cashId,
    List<int> movementIds,
    String voucher,
  ) async {
    final user = await (_db.select(_db.users)
          ..where((u) => u.id.equals(r.executedBy)))
        .getSingleOrNull();
    final snapshot = jsonEncode({
      'returnVoucher': voucher,
      'originalJeId': t.entry.id,
      'originalJeNumber': t.entry.entryNumber,
      'reversalJeIds': [mirrorId, cashId],
      'cashSide': r.cashSide.name,
      if (r.shiftId != null) 'shiftId': r.shiftId,
      if (plan.shiftEntryNumber != null) 'shiftCloseJe': plan.shiftEntryNumber,
      'movementIds': movementIds,
      'reason': r.reason.trim(),
      'executedBy': r.executedBy,
      'approvedBy': r.approvedBy,
      'approvedAt': DateTime.now().toIso8601String(),
      if ((r.evidence ?? '').trim().isNotEmpty) 'evidence': r.evidence!.trim(),
    });
    return _db.logActivity(
      userId: r.executedBy,
      userName: user?.displayName ?? user?.username ?? '#${r.executedBy}',
      action: 'sales_return_reversed',
      entityType: 'invoice',
      entityId: original.id,
      description: 'عكس مرتجع $voucher على فاتورة ${original.invoiceNumber}'
          ' — السبب: ${r.reason.trim()}',
      newValue: snapshot,
      amount: plan.amount,
    );
  }
}
