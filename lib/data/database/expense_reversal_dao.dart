// Accounting reversal of an expense voucher after its shift is closed (S-EXP).
//
// A closed shift is counted and signed; its expense must not vanish. Instead of
// the soft delete used for a cancellation inside the open shift, a REVERSAL
// document is created:
//   * a `receipt` safe-transaction (category `expense_reversal`) that returns
//     the amount to the safe, linked to the original by `referenceType` /
//     `referenceId` and by a deterministic global id (unique, so a second
//     reversal is impossible and client/server converge on one row);
//   * the mirror journal entries of the original, dated today (an open period);
//   * the ORIGINAL row stays untouched and visible in the closed shift.
// No schema change: the link lives in columns that already exist.
import 'package:drift/drift.dart';

import 'database.dart';

/// A reversal refused for a business reason; [code] is the machine code the
/// host maps to an HTTP answer.
class ExpenseReversalRejected implements Exception {
  const ExpenseReversalRejected(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => 'ExpenseReversalRejected($code): $message';
}

extension ExpenseReversalDao on AppDatabase {
  /// The reversal document of [original], or null when it was never reversed.
  Future<SafeTransactionData?> expenseReversalOf(
    SafeTransactionData original,
  ) async {
    final gid = original.globalId;
    if (gid == null || gid.isEmpty) return null;
    return (select(safeTransactions)
          ..where((t) => t.globalId.equals(expenseReversalGlobalId(gid)))
          ..limit(1))
        .getSingleOrNull();
  }

  /// Reverses expense [transactionId] with a linked document. Returns the id
  /// of the reversal row. All checks and writes are one transaction.
  ///
  /// Partial reversal does not exist: the whole amount is reversed.
  Future<int> reverseExpenseTransaction({
    required int transactionId,
    required String reason,
    required int actorUserId,
  }) {
    return transaction(() async {
      final tx = await (select(safeTransactions)
            ..where((t) => t.id.equals(transactionId) & t.deletedAt.isNull()))
          .getSingleOrNull();
      if (tx == null) {
        throw const ExpenseReversalRejected('not_found', 'الحركة غير موجودة');
      }
      if (!isCancellableExpenseVoucher(
        transactionType: tx.transactionType,
        category: tx.category,
        referenceType: tx.referenceType,
        partyId: tx.partyId,
        employeeId: tx.employeeId,
      )) {
        throw const ExpenseReversalRejected(
            'not_an_expense', 'لا يُعكس بهذا المسار إلا مصروف');
      }
      final gid = tx.globalId;
      if (gid == null || gid.isEmpty) {
        throw const ExpenseReversalRejected('no_global_id',
            'سند قديم بلا معرّف عالمي: لا يُعكس آلياً');
      }
      if (await expenseReversalOf(tx) != null) {
        throw const ExpenseReversalRejected(
            'already_reversed', 'هذا المصروف معكوس مسبقاً');
      }
      final why = reason.trim();
      if (why.isEmpty) {
        throw const ExpenseReversalRejected(
            'reason_required', 'سبب العكس إلزامي');
      }
      final now = DateTime.now();
      // The reversal is posted today: today's period must be open. The
      // original's (possibly closed) period is not touched.
      await accountingDao.validateFinancialPeriod(now, operation: 'عكس مصروف');

      final safe = await (select(safes)..where((s) => s.id.equals(tx.safeId)))
          .getSingleOrNull();
      if (safe == null) {
        throw const ExpenseReversalRejected(
            'safe_not_found', 'خزنة الحركة غير موجودة');
      }
      await adjustSafeBalance(safe.id, tx.amount);
      final reversalId = await into(safeTransactions).insert(
        SafeTransactionsCompanion.insert(
          voucherNumber: 'REV-${tx.voucherNumber}',
          safeId: safe.id,
          transactionType: 'receipt',
          category: kExpenseReversalCategory,
          amount: tx.amount,
          balanceAfter: safe.balance + tx.amount,
          referenceType: const Value(kExpenseReversalReferenceType),
          referenceId: Value(tx.id),
          description: Value('عكس مصروف ${tx.voucherNumber} — السبب: $why'),
          userId: Value(actorUserId),
          costCenterId: Value(tx.costCenterId),
          globalId: Value(expenseReversalGlobalId(gid)),
          createdAt: Value(now),
          // The delta pull (GET /api/sync/pull) serves only rows with a stamp:
          // written explicitly so the clients always receive the reversal.
          lastModifiedAt: Value(now),
        ),
      );

      // Mirror journal entries of the original, same deterministic ids as the
      // cancellation path (a voucher is cancelled OR reversed, never both).
      for (final refType in const ['payment', 'payment_voucher']) {
        await reverseAutoPostedJournalEntriesFor(
          referenceType: refType,
          referenceId: tx.id,
          voidReferenceType: '${refType}_void',
          sourceGlobalId: '$gid-$refType',
          description: 'قيد عكسى — عكس مصروف ${tx.voucherNumber}',
          costCenterId: tx.costCenterId,
          branchId: safe.branchId,
          requireAutoPosted: false,
        );
      }
      return reversalId;
    });
  }
}
