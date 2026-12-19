// قيدُ «الطرف النقدي» R2 لعكس المرتجع (تصميم §2.3، قرار المحاسب البنود 2–4):
// (ج) خسائرُ أخطاء تشغيل، (د) تسويةٌ مقابل فائض وردية بحدٍّ هو فائضُها المتبقّي.
import 'package:drift/drift.dart' hide isNull, isNotNull;

import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import '../../domain/models/return_reversal_request.dart';
import 'sales_return_reversal_target.dart';

/// خطةُ R2 بعد التحقق من كلِّ شروطها وقبل أيّ كتابة.
class ReversalCashPlan {
  const ReversalCashPlan({
    required this.debitAccountId,
    required this.creditAccountId,
    required this.amount,
    required this.label,
    this.shiftEntryNumber,
  });
  final int debitAccountId;
  final int creditAccountId;
  final double amount;
  final String label;
  final String? shiftEntryNumber;
}

int _minor(double v) => FinancialUtils.toMinorUnits(v);

Future<Account> _mapped(AppDatabase db, String purpose, String what) async {
  final code = await db.getMappedAccountCode(
      purpose, AccountingDao.accountPurposes[purpose]!);
  final acc = await db.getAccountByCode(code);
  if (acc == null) throw ReturnReversalException('حساب $what غير مربوط');
  return acc;
}

Future<ReversalCashPlan> planReversalCash(
  AppDatabase db,
  ReturnReversalRequest r,
  ReturnReversalTarget t,
) async {
  final cash = t.cash;
  if (cash == null) {
    throw const ReturnReversalException(
        'لا حركةَ صرفٍ نقديٍّ مسجَّلة لهذا المرتجع');
  }
  final amount = cash.amount.abs();
  final safe = await db.getSafeById(cash.safeId);
  final cashAccount = await db.resolveSafeGlAccount(safe) ??
      await db.getLeafAccountByPurpose('cash');
  if (cashAccount == null) {
    throw const ReturnReversalException('حساب الصندوق غير مربوط');
  }
  final paid = t.lines
      .where((l) => l.accountId == cashAccount.id)
      .fold<double>(0, (s, l) => s + l.credit);
  if (_minor(paid) < _minor(amount)) {
    throw const ReturnReversalException('القيد الأصلي لا يطابق صرف الخزنة');
  }
  switch (r.cashSide) {
    case ReturnReversalCashSide.operatingLoss:
      final loss = await _mapped(db, 'cash_shortage', 'العجز النقدي');
      return ReversalCashPlan(
          debitAccountId: loss.id,
          creditAccountId: cashAccount.id,
          amount: amount,
          label: 'خسائر أخطاء تشغيل');
    case ReturnReversalCashSide.shiftSurplus:
      return _surplusPlan(db, r, t, cashAccount.id, amount);
  }
}

Future<ReversalCashPlan> _surplusPlan(
  AppDatabase db,
  ReturnReversalRequest r,
  ReturnReversalTarget t,
  int cashAccountId,
  double amount,
) async {
  final shiftId = r.shiftId;
  if (shiftId == null) {
    throw const ReturnReversalException('الخيار (د) يتطلب تحديد الوردية');
  }
  final shift = await (db.select(db.shifts)..where((s) => s.id.equals(shiftId)))
      .getSingleOrNull();
  final end = shift?.endTime;
  if (shift == null || shift.status != 'closed' || end == null) {
    throw const ReturnReversalException('الوردية غير موجودة أو غير مغلقة');
  }
  final at = t.entry.createdAt;
  if (at.isBefore(shift.startTime) || at.isAfter(end)) {
    throw const ReturnReversalException('المرتجع خارج نطاق وقت هذه الوردية');
  }
  final close = await (db.select(db.journalEntries)
        ..where((e) =>
            e.referenceType.equals('shift_close') &
            e.referenceId.equals(shiftId) &
            e.isDeleted.equals(false) &
            e.isPosted.equals(true))
        ..limit(1))
      .getSingleOrNull();
  final surplus = await _mapped(db, 'cash_surplus', 'فائض النقدية');
  final recorded = close == null ? 0.0 : await _surplusOf(db, close.id, surplus.id);
  final settled = await _settled(db, close?.entryNumber, surplus.id);
  if (close == null || _minor(amount) > _minor(recorded) - _minor(settled)) {
    throw const ReturnReversalSurplusExceededException(
        'المبلغ يتجاوز فائض الوردية المتبقّي المسجَّل في قيد إقفالها');
  }
  return ReversalCashPlan(
      debitAccountId: surplus.id,
      creditAccountId: cashAccountId,
      amount: amount,
      label: 'تصحيح فائض وردية #$shiftId (${close.entryNumber})',
      shiftEntryNumber: close.entryNumber);
}

Future<double> _surplusOf(AppDatabase db, int entryId, int accountId) async {
  final rows = await (db.select(db.journalEntryLines)
        ..where((l) => l.entryId.equals(entryId) & l.accountId.equals(accountId)))
      .get();
  return rows.fold<double>(0, (s, l) => s + l.credit - l.debit);
}

/// ما سُوّي سابقاً من فائض هذه الوردية بقيود `-revcash` المشيرة إلى قيدها.
Future<double> _settled(AppDatabase db, String? closeNumber, int accountId) async {
  if (closeNumber == null) return 0;
  final entries = await (db.select(db.journalEntries)
        ..where((e) =>
            e.globalId.like('%-revcash') &
            e.isDeleted.equals(false) &
            e.reference.like('%|$closeNumber')))
      .get();
  var sum = 0.0;
  for (final e in entries) {
    sum += -await _surplusOf(db, e.id, accountId);
  }
  return sum;
}
