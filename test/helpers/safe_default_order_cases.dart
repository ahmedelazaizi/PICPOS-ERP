// خزنةُ الحركة بلا `safeId` لا تتبع ترتيبَ الصفوف في القاعدة، على المحرّكين.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'reporting_sales_fixture.dart';

void safeDefaultOrderCases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late ReportingFixture f;
  late int customer, cash, bank;

  Future<double> balance(int id) async => (await db.getSafeById(id))!.balance;

  // على PostgreSQL ينقل UPDATE الصفَّ إلى آخر الجدول فيتغيّر أوّلُ ما يُقرأ.
  Future<void> touch(int safeId) => db.adjustSafeBalance(safeId, 1);

  Future<int> safeOf(int txnId) async => (await (db.select(db.safeTransactions)
            ..where((t) => t.id.equals(txnId)))
          .getSingle())
      .safeId;

  setUpAll(() async {
    db = await boot();
    f = ReportingFixture(db);
    await f.seed();
    customer = await f.customer('عميل بلا خزنة');
    final seeded = await (db.select(db.safes)
          ..where((s) => s.isDefault.equals(true))
          ..orderBy([(s) => OrderingTerm.asc(s.id)]))
        .get();
    cash = seeded.firstWhere((s) => s.safeType == 'cash').id;
    bank = seeded.firstWhere((s) => s.safeType == 'bank').id;
  });
  tearDownAll(dispose);

  test('الافتراضيّ العامّ نقدٌ ولو تغيّر ترتيبُ الصفوف أو سبقه البنك', () async {
    await touch(cash);
    expect((await db.getDefaultSafe())!.id, cash);
    expect((await db.getTreasurySummary()).currentBalance, await balance(cash));
  });

  test('سندا القبض والصرف بلا خزنة لا يمسّان البنك', () async {
    await touch(cash);
    final cashBefore = await balance(cash);
    final bankBefore = await balance(bank);
    final receipt = await db.createReceiptVoucher(
        amount: 10, category: 'sales', partyId: customer, userId: f.user);
    await touch(cash);
    final payment = await db.createPaymentVoucher(
        amount: 4, category: 'other', userId: f.user);

    expect(await safeOf(receipt), cash);
    expect(await safeOf(payment), cash);
    expect(await balance(bank), bankBefore);
    expect(await balance(cash), closeTo(cashBefore + 1 + 10 - 4, 1e-9));
  });

  test('تحصيلُ فاتورةٍ بلا خزنة يقع على النقد', () async {
    final warehouse = await f.warehouse('مخزن التحصيل', null);
    final invoice = await f.invoice('SD-1', warehouse, DateTime.now(),
        total: 25, paid: 0, customerId: customer, status: 'pending');
    await touch(cash);
    final bankBefore = await balance(bank);
    await db.addSalesPayment(invoiceId: invoice, amount: 25, userId: f.user);

    final row = await (db.select(db.safeTransactions)
          ..where((t) => t.partyId.equals(customer) & t.amount.equals(25)))
        .getSingle();
    expect(row.safeId, cash);
    expect(await balance(bank), bankBefore);
  });

  test('من سمّى خزنةً بقي عليها', () async {
    final receipt = await db.createReceiptVoucher(
        amount: 3,
        category: 'sales',
        partyId: customer,
        safeId: bank,
        userId: f.user);
    expect(await safeOf(receipt), bank);
  });

  test('افتراضيّ النوع ثابتٌ مع خزنتين افتراضيتين، وبديلُه كذلك', () async {
    Future<int> safe(String name, String type, {required bool isDefault}) =>
        db.into(db.safes).insert(SafesCompanion.insert(
            name: name,
            safeType: Value(type),
            isDefault: Value(isDefault)));
    await safe('نقد ثانٍ', 'cash', isDefault: true);
    await touch(cash);
    expect((await db.getDefaultSafeByType('cash'))!.id, cash);
    expect((await db.getDefaultSafe())!.id, cash);

    final first = await safe('محفظة أولى', 'wallet', isDefault: false);
    await safe('محفظة ثانية', 'wallet', isDefault: false);
    await touch(first);
    expect((await db.getDefaultSafeByType('wallet'))!.id, first);
  });
}
