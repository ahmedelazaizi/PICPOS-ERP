// ج2-04 / م-ح-50: التجيير يحرّك رصيد بطاقة المُجيَّر إليه بقاعدة المقارنة
// القائمة بين بطاقة الطرف وحسابه الفرعي في الأستاذ. لا تغيير في القيود ولا
// توسعة تجيير (م-ح-26).
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int customerId;
  late int supplierId;
  late int otherCustomerId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    final actor = await (db.select(db.users)..where((u) => u.id.equals(1)))
        .getSingleOrNull();
    if (actor == null) {
      await db.into(db.users).insert(UsersCompanion.insert(
          id: const Value(1), username: 'usr1', passwordHash: 'x', displayName: 'U1'));
    }
    customerId = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل ج2-04', isCustomer: const Value(true)));
    otherCustomerId = await db.insertParty(PartiesCompanion.insert(
        name: 'عميل آخر ج2-04', isCustomer: const Value(true)));
    supplierId = await db.insertParty(PartiesCompanion.insert(
        name: 'مورد ج2-04',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
  });
  tearDown(() => db.close());

  Future<double> ledger(int accountId) async => ((await db.customSelect(
              'SELECT COALESCE(SUM(l.debit - l.credit),0) AS v FROM journal_entry_lines l '
              'JOIN journal_entries e ON e.id = l.entry_id '
              'WHERE l.account_id = ? AND e.is_deleted = 0',
              variables: [Variable(accountId)])
          .getSingle())
        .read<double>('v'));

  Future<double> card(int id) async => (await db.getPartyById(id))!.balance;
  Future<int> acc(int id) async => (await db.getPartyById(id))!.accountId!;

  Future<int> newPaper(double amount, {String no = 'CHQ-J204'}) =>
      db.createCommercialPaper(
        paperNumber: no,
        type: 'cheque',
        direction: 'received',
        partyId: customerId,
        amount: amount,
        issueDate: DateTime(2026, 11, 1),
        dueDate: DateTime(2026, 12, 1),
      );

  Future<void> expectNoMismatch() async =>
      expect(await db.getPartyBalanceMismatches(), isEmpty,
          reason: 'بطاقة كل طرف = حسابه الفرعي في الأستاذ');

  test('شيك عادي مجيَّر لمورد: بطاقة المورد = حسابه الفرعي (−500) ولا ازدواج',
      () async {
    final id = await newPaper(500);
    expect(await card(customerId), closeTo(-500, 0.001));
    await db.changePaperStatus(
        paperId: id, newStatus: 'endorsed', changedBy: 1, endorsedToPartyId: supplierId);
    // قيد التجيير مدين الحساب الفرعي للمورد 500 ⇒ التزامه ينقص 500.
    expect(await ledger(await acc(supplierId)), closeTo(500, 0.001));
    expect(await card(supplierId), closeTo(-500, 0.001));
    expect(await card(customerId), closeTo(-500, 0.001),
        reason: 'بطاقة العميل الأصلي لا تتغير بالتجيير');
    await expectNoMismatch();

    // إعادة الطلب بنفس الحالة لا تضاعف الأثر.
    await db.changePaperStatus(
        paperId: id, newStatus: 'endorsed', changedBy: 1, endorsedToPartyId: supplierId);
    expect(await card(supplierId), closeTo(-500, 0.001), reason: 'لا ازدواج');
    await expectNoMismatch();
  });

  test('تجيير لطرف عميل: القاعدة (مدين − دائن) فتزيد بطاقته 250', () async {
    final id = await newPaper(250, no: 'CHQ-J204-B');
    await db.changePaperStatus(
        paperId: id,
        newStatus: 'endorsed',
        changedBy: 1,
        endorsedToPartyId: otherCustomerId);
    expect(await card(otherCustomerId), closeTo(250, 0.001));
    expect(await ledger(await acc(otherCustomerId)), closeTo(250, 0.001));
    await expectNoMismatch();
  });

  test('مسار إعادة الإصدار (reissueToParty) يحرّك البطاقة مرة واحدة', () async {
    final id = await newPaper(125, no: 'CHQ-J204-C');
    await db.reissueToParty(paperId: id, newPartyId: supplierId, changedBy: 1);
    expect(await card(supplierId), closeTo(-125, 0.001));
    await expectNoMismatch();
  });

  test('ارتداد المجيَّر: البطاقات تبقى مطابقة للأستاذ (القيد لا يعكس المظهَّر له)',
      () async {
    final id = await newPaper(300, no: 'CHQ-J204-D');
    await db.changePaperStatus(
        paperId: id, newStatus: 'endorsed', changedBy: 1, endorsedToPartyId: supplierId);
    // H10: the bounce is refused until CH-1; nothing moves.
    await expectLater(
        db.changePaperStatus(paperId: id, newStatus: 'bounced', changedBy: 1),
        throwsStateError);
    expect(await card(customerId), closeTo(-300, 0.001));
    expect(await card(supplierId), closeTo(-300, 0.001));
    await expectNoMismatch();
  });
}