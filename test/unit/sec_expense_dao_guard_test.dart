// S-EXP, lowest layer: the DAO itself refuses anything that is not an expense,
// so a caller that bypasses the host (the POS dialog, a service) cannot
// roll back a receipt, a transfer, a refund, a purchase or a party payment.
// Also the pure definition of «expense» and the reversal document's rules.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/expense_reversal_dao.dart';

void main() {
  late AppDatabase db;
  late int safeId;
  var n = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    safeId = (await db.getDefaultSafeByType('cash'))!.id;
  });
  tearDown(() => db.close());

  Future<int> insert(String type, String cat,
          {String? ref, int? party, int? employee}) =>
      db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
            voucherNumber: 'D-${++n}',
            safeId: safeId,
            transactionType: type,
            category: cat,
            amount: 40,
            balanceAfter: 0,
            referenceType: Value(ref),
            referenceId: Value(ref == null ? null : 3),
            partyId: Value(party),
            employeeId: Value(employee),
            globalId: Value('dao-gid-$n'),
          ));

  Future<double> balance() async => (await db.getSafeById(safeId))!.balance;

  test('pure definition: only a plain expense payment qualifies', () {
    bool k(String t, String c, {String? r, int? p, int? e}) =>
        isCancellableExpenseVoucher(
            transactionType: t,
            category: c,
            referenceType: r,
            partyId: p,
            employeeId: e);
    expect(k('payment', 'other_expense'), isTrue);
    expect(k('payment', 'salary'), isTrue); // POS expense category
    expect(k('payment', 'x', r: 'payment_voucher'), isTrue);
    expect(k('receipt', 'other'), isFalse);
    expect(k('payment', 'transfer'), isFalse);
    expect(k('payment', 'payment_adjustment'), isFalse);
    expect(k('payment', 'customer_refund'), isFalse);
    expect(k('payment', 'expense', r: 'purchase'), isFalse);
    expect(k('payment', 'expense', r: 'op_expense'), isFalse);
    expect(k('payment', 'expense', p: 1), isFalse);
    expect(k('payment', 'expense', e: 1), isFalse);
    expect(k('payment', 'employee_advance'), isFalse);
  });

  test('deleteExpenseTransaction refuses a receipt voucher and changes nothing',
      () async {
    final id = await db.createReceiptVoucher(
        amount: 500, category: 'other', safeId: safeId, userId: 1);
    final before = await balance();
    await expectLater(db.deleteExpenseTransaction(id), throwsA(isA<StateError>()));
    expect(await balance(), closeTo(before, 0.001));
    final row = await (db.select(db.safeTransactions)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    expect(row.deletedAt, isNull);
  });

  test('deleteExpenseTransaction refuses purchase / party / transfer rows',
      () async {
    final ids = [
      await insert('payment', 'expense', ref: 'purchase'),
      await insert('payment', 'expense', party: 1),
      await insert('payment', 'transfer'),
      await insert('receipt', 'transfer'),
    ];
    final before = await balance();
    for (final id in ids) {
      await expectLater(
          db.deleteExpenseTransaction(id), throwsA(isA<StateError>()),
          reason: 'id=$id');
    }
    expect(await balance(), closeTo(before, 0.001));
  });

  test('reverseExpenseTransaction refuses a receipt; reason is mandatory; '
      'a second reversal is refused', () async {
    final receipt = await insert('receipt', 'other');
    await expectLater(
        db.reverseExpenseTransaction(
            transactionId: receipt, reason: 'x', actorUserId: 1),
        throwsA(isA<ExpenseReversalRejected>()
            .having((e) => e.code, 'code', 'not_an_expense')));

    final expense = await db.createPaymentVoucher(
        amount: 75,
        category: 'other_expense',
        safeId: safeId,
        userId: 1,
        globalId: 'dao-rev-1');
    await expectLater(
        db.reverseExpenseTransaction(
            transactionId: expense, reason: '  ', actorUserId: 1),
        throwsA(isA<ExpenseReversalRejected>()
            .having((e) => e.code, 'code', 'reason_required')));

    final opening = await balance();
    final revId = await db.reverseExpenseTransaction(
        transactionId: expense, reason: 'خطأ', actorUserId: 1);
    expect(await balance(), closeTo(opening + 75, 0.001));
    final rev = await (db.select(db.safeTransactions)
          ..where((t) => t.id.equals(revId)))
        .getSingle();
    expect([rev.referenceType, rev.referenceId, rev.category],
        ['expense_reversal', expense, 'expense_reversal']);
    await expectLater(
        db.reverseExpenseTransaction(
            transactionId: expense, reason: 'again', actorUserId: 1),
        throwsA(isA<ExpenseReversalRejected>()
            .having((e) => e.code, 'code', 'already_reversed')));
    expect(await balance(), closeTo(opening + 75, 0.001));
  });
}
