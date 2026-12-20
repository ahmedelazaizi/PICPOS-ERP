// «صرف مستحق مرتجع» — الدفعة 4 (قرار المحاسب، البند 8): اعتمادُ المرتجع
// المؤجَّل لا يحرّك نقداً، والمستحقُّ للعميل يُصرَف بعملية مستقلة مؤكَّدة.
// معاملةٌ واحدة: صفُّ خزنة `payment` بفئة `sales_return_payout` (ومرجعه
// `SRET-N`)، وقيدٌ مدين ذمة العميل / دائن صندوق الدرج، ورصيدُ العميل.
import 'package:drift/drift.dart' hide isNull, isNotNull;

import '../../core/permissions/permission_codes.dart';
import '../../core/utils/financial_utils.dart';
import '../../data/database/daos/sales_return_value_cap.dart';
import '../../data/database/database.dart';
import '../../data/database/permission_grant_mode.dart';
import '../../domain/entities/accounting_entities.dart' show JournalLine;

/// أصلُ كلِّ رفضٍ صريحٍ من الخدمة (نصٌّ عربيٌّ جاهزٌ للعرض)؛ لا أثرَ جزئياً.
class ReturnPayoutException implements Exception {
  const ReturnPayoutException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// المستحقُّ نفسُه صُرف سابقاً (`global_id` الحتمي).
class ReturnPayoutAlreadyPaidException extends ReturnPayoutException {
  const ReturnPayoutAlreadyPaidException(super.message);
}

/// لا وردية مفتوحة على درج الصارف.
class ReturnPayoutShiftRequiredException extends ReturnPayoutException {
  const ReturnPayoutShiftRequiredException(super.message);
}

/// مستحقُّ سندِ مرتجعٍ واحد لعميل.
class ReturnPayable {
  const ReturnPayable({
    required this.returnVoucher,
    required this.originalInvoiceId,
    required this.due,
    required this.paid,
    required this.payable,
  });

  final String returnVoucher;
  final int originalInvoiceId;

  /// مجموع مذكّرات `sales_return_balance` للسند.
  final double due;

  /// ما صُرف سابقاً لهذا السند.
  final double paid;

  /// ما يجوز صرفُه الآن: `due - paid` مقصوصاً برصيد العميل الدائن الفعلي.
  final double payable;
}

class ReturnPayoutResult {
  const ReturnPayoutResult({
    required this.safeTransactionId,
    required this.journalEntryId,
    required this.safeId,
    required this.shiftId,
    required this.amount,
  });

  final int safeTransactionId;
  final int journalEntryId;
  final int safeId;
  final int shiftId;
  final double amount;
}

class ReturnRefundPayoutService {
  ReturnRefundPayoutService(this._db, {this.debugAfterSafeWrite});
  final AppDatabase _db;

  /// نقطةُ حقنٍ للاختبار فقط: بعد كتابة صفّ الخزنة وقبل ما يليه.
  final Future<void> Function()? debugAfterSafeWrite;

  static String payoutGlobalId(String originalGid, String voucher) =>
      'sret-payout-$originalGid-$voucher';

  static int _minor(double v) => FinancialUtils.toMinorUnits(v);

  /// مستحقاتُ العميل غيرُ المصروفة، الأقدمُ أولاً، مقصوصةً برصيده الدائن.
  Future<List<ReturnPayable>> payablesForCustomer(int customerId) async {
    final rows = await _db.customSelect('''
      SELECT m.voucher_number AS voucher, m.reference_id AS invoice_id,
             SUM(m.amount) AS due, MIN(m.id) AS first_id,
             COALESCE((SELECT SUM(p.amount) FROM safe_transactions p
                WHERE p.category = 'sales_return_payout'
                  AND p.voucher_number = m.voucher_number
                  AND p.reference_id = m.reference_id
                  AND p.deleted_at IS NULL), 0) AS paid
      FROM safe_transactions m
      WHERE m.category = 'sales_return_balance' AND m.transaction_type = 'memo'
        AND m.party_id = ? AND m.deleted_at IS NULL
      GROUP BY m.voucher_number, m.reference_id
      ORDER BY first_id
    ''', variables: [Variable<int>(customerId)]).get();
    var credit = await _customerCredit(customerId);
    final out = <ReturnPayable>[];
    for (final r in rows) {
      final due = (r.data['due'] as num).toDouble();
      final paid = (r.data['paid'] as num).toDouble();
      final open = due - paid;
      if (_minor(open) <= 0) continue;
      final pay = open < credit ? open : credit;
      credit -= pay;
      out.add(ReturnPayable(
        returnVoucher: '${r.data['voucher']}',
        originalInvoiceId: (r.data['invoice_id'] as num).toInt(),
        due: due,
        paid: paid,
        payable: pay < 0 ? 0 : pay,
      ));
    }
    return out;
  }

  Future<double> _customerCredit(int customerId) async {
    final p = await (_db.select(_db.parties)
          ..where((t) => t.id.equals(customerId)))
        .getSingleOrNull();
    final b = p?.balance ?? 0;
    return b < 0 ? -b : 0;
  }

  /// يصرف [amount] من مستحق [returnVoucher] للعميل من درج [payerUserId].
  Future<ReturnPayoutResult> pay({
    required int originalInvoiceId,
    required String returnVoucher,
    required double amount,
    required int payerUserId,
  }) {
    if (_minor(amount) <= 0) {
      throw const ReturnPayoutException('مبلغ الصرف يجب أن يكون أكبر من صفر');
    }
    return ReturnInvoiceLock.run(
      originalInvoiceId,
      () => _db.transaction(
          () => _run(originalInvoiceId, returnVoucher.trim(), amount, payerUserId)),
    );
  }

  Future<ReturnPayoutResult> _run(
      int invoiceId, String voucher, double amount, int payer) async {
    if (!await _db.userHasUnconditionalPermission(
        payer, PermissionCodes.treasuryPaymentsCreate)) {
      throw const ReturnPayoutException('لا تملك صلاحية صرف مستحقات المرتجعات');
    }
    final shift = await _db.resolveOpenShiftForDrawer(payer);
    if (shift == null) {
      throw const ReturnPayoutShiftRequiredException(
          'لا توجد وردية مفتوحة على هذا الدرج. افتح وردية أولاً ثم أعد الصرف.');
    }
    final invoice = await _db.getSalesInvoiceById(invoiceId);
    final customerId = invoice?.customerId;
    if (invoice == null || customerId == null) {
      throw const ReturnPayoutException('الفاتورة الأصلية أو العميل غير موجود');
    }
    final gid = payoutGlobalId(invoice.globalId ?? 'inv${invoice.id}', voucher);
    final dup = await (_db.select(_db.safeTransactions)
          ..where((t) => t.globalId.equals(gid))
          ..limit(1))
        .getSingleOrNull();
    if (dup != null) {
      throw ReturnPayoutAlreadyPaidException(
          'مستحق المرتجع $voucher صُرف سابقاً ولا يُصرف مرتين');
    }
    final open = (await payablesForCustomer(customerId))
        .where((p) =>
            p.returnVoucher == voucher && p.originalInvoiceId == invoice.id)
        .toList();
    if (open.isEmpty) {
      throw ReturnPayoutException('لا مستحق غير مصروف للمرتجع $voucher');
    }
    final remaining = open.single.due - open.single.paid;
    if (_minor(amount) > _minor(remaining)) {
      throw ReturnPayoutException(
          'المبلغ يتجاوز المستحق غير المصروف (${remaining.toStringAsFixed(2)})');
    }
    if (_minor(amount) > _minor(await _customerCredit(customerId))) {
      throw const ReturnPayoutException('المبلغ يتجاوز رصيد العميل الدائن');
    }

    // درجُ وردية الصارف نفسِها — لا خزنةَ عامةٌ ولا وردية أخرى.
    final safe = await _db.resolveRefundSafe(userId: shift.userId);
    if (safe == null || safe.safeType != 'cash') {
      throw const ReturnPayoutException('لا توجد خزنة نقدية صالحة لدرج الصارف');
    }
    final customerAcc = await _customerAccountId(customerId);
    final cashAcc = (await _db.resolveSafeGlAccount(safe))?.id;
    if (customerAcc == null || cashAcc == null) {
      throw const ReturnPayoutException('تعذّر تحديد حسابَي القيد (الذمة/الصندوق)');
    }

    await _db.adjustSafeBalance(safe.id, -amount);
    final txnId = await _db.into(_db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            voucherNumber: voucher,
            safeId: safe.id,
            transactionType: 'payment',
            category: 'sales_return_payout',
            amount: amount,
            balanceAfter: safe.balance - amount,
            referenceType: const Value('sales_return_payout'),
            referenceId: Value(invoice.id),
            partyId: Value(customerId),
            description: Value('صرف مستحق مرتجع $voucher'),
            userId: Value(payer),
            globalId: Value(gid),
          ),
        );
    await debugAfterSafeWrite?.call();
    await _db.adjustPartyBalance(customerId, amount);
    final jeId = await _db.createJournalEntry(
      description: 'صرف مستحق مرتجع $voucher للعميل',
      date: DateTime.now(),
      lines: [
        JournalLine(
            accountId: customerAcc, debit: amount, description: 'ذمة العميل'),
        JournalLine(
            accountId: cashAcc,
            credit: amount,
            description: 'صرف من ${safe.name}'),
      ],
      referenceType: 'sales_return_payout',
      referenceId: txnId,
      isAutoPosted: true,
      branchId: safe.branchId,
      globalId: '$gid-je',
      createdBy: payer,
      reference: voucher,
    );
    return ReturnPayoutResult(
      safeTransactionId: txnId,
      journalEntryId: jeId,
      safeId: safe.id,
      shiftId: shift.id,
      amount: amount,
    );
  }

  /// حسابُ ذمة العميل (فرعُه 1121-… أو 1121-CASH)، وإلا حسابُ الذمم العام.
  Future<int?> _customerAccountId(int customerId) async {
    final party = await (_db.select(_db.parties)
          ..where((t) => t.id.equals(customerId)))
        .getSingleOrNull();
    if (party?.accountId != null) {
      final sub = await _db.getAccountById(party!.accountId!);
      if (sub != null) return sub.id;
    }
    final control = await _db.getAccountByCode(await _db.getMappedAccountCode(
        'receivables', AccountingDao.accountPurposes['receivables']!));
    return control?.id;
  }
}
