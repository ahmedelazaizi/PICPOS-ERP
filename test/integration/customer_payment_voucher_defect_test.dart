import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/services/credit_limit_guard.dart';
import 'package:picpos_erp/services/sync/strategies/party_sync_strategy.dart';

import '../scenarios/scenario_world.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ScenarioWorld world;

  setUp(() async => world = await ScenarioWorld.create());
  tearDown(() async => world.dispose());

  test('customer advance refunded in full clears balance and statement', () async {
    final db = world.db;
    final customer = await world.addCustomer('Refund customer');
    await db.createReceiptVoucher(
      amount: 500.000, category: 'customers', partyId: customer,
      safeId: world.cashSafeId, userId: world.userId,
    );
    expect((await db.getPartyById(customer))!.balance, closeTo(-500.000, 0.001));
    final voucherId = await db.createPaymentVoucher(
      amount: 500.000, category: 'customers', partyId: customer,
      safeId: world.cashSafeId, userId: world.userId,
    );
    final journal = await (db.select(db.journalEntries)
          ..where((e) => e.referenceType.equals('payment_voucher') & e.referenceId.equals(voucherId)))
        .getSingle();
    final lines = await (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(journal.id))).get();
    final party = (await db.getPartyById(customer))!;
    expect(lines.singleWhere((l) => l.accountId == party.accountId).debit, closeTo(500.000, 0.001));
    final safe = await (db.select(db.safes)..where((s) => s.id.equals(world.cashSafeId))).getSingle();
    final cashAccount = safe.linkedAccountId ?? (await db.getAccountByCode('1111'))!.id;
    expect(lines.singleWhere((l) => l.accountId == cashAccount).credit, closeTo(500.000, 0.001));
    expect((await db.getPartyById(customer))!.balance, closeTo(0.000, 0.001));
    final statement = await db.getPartyStatement(customer);
    final receipt = statement.singleWhere((e) => e.entryType == 'receipt');
    final payment = statement.singleWhere((e) => e.entryType == 'payment');
    expect(receipt.credit, closeTo(500.000, 0.001));
    expect(payment.debit, closeTo(500.000, 0.001));
    expect(statement.last.balance, closeTo(0.000, 0.001));
  });

  test('customer payment and discount before statement window enter opening balance', () async {
    final db = world.db;
    final customer = await world.addCustomer('Historical refund');
    final voucherId = await db.createPaymentVoucher(amount: 100.000, discount: 10.000,
        category: 'customers', partyId: customer, safeId: world.cashSafeId);
    final oldDate = DateTime.now().subtract(const Duration(days: 3));
    await (db.update(db.safeTransactions)..where((t) => t.id.equals(voucherId)))
        .write(SafeTransactionsCompanion(createdAt: Value(oldDate)));
    final entries = await db.getPartyStatement(customer,
        fromDate: DateTime.now().subtract(const Duration(days: 1)));
    expect(entries.single.entryType, 'opening');
    expect(entries.single.balance, closeTo(110.000, 0.001));
  });

  for (final (amount, expected) in [(200.000, -300.000), (800.000, 300.000)]) {
    test('customer advance 500.000 less payment $amount yields $expected', () async {
      final customer = await world.addCustomer('Partial or excess');
      await world.db.createReceiptVoucher(amount: 500.000, category: 'customers',
          partyId: customer, safeId: world.cashSafeId);
      await world.db.createPaymentVoucher(amount: amount, category: 'customers',
          partyId: customer, safeId: world.cashSafeId);
      expect((await world.db.getPartyById(customer))!.balance, closeTo(expected, 0.001));
      expect((await world.db.getPartyStatement(customer)).last.balance, closeTo(expected, 0.001));
    });
  }

  test('customer debit balance and payment discount increase debit', () async {
    final customer = await world.addCustomer('Debit customer');
    await world.db.adjustPartyBalance(customer, 300.000);
    await world.db.createPaymentVoucher(amount: 100.000, discount: 10.000,
        category: 'customers', partyId: customer, safeId: world.cashSafeId);
    expect((await world.db.getPartyById(customer))!.balance, closeTo(410.000, 0.001));
    final statement = await world.db.getPartyStatement(customer);
    expect(statement.singleWhere((e) => e.entryType == 'discount').debit, closeTo(10.000, 0.001));
  });

  test('customer debit 300.000 and payment 100.000 yields 400.000', () async {
    final customer = await world.addCustomer('Debit customer without discount');
    await world.db.adjustPartyBalance(customer, 300.000);
    await world.db.createPaymentVoucher(amount: 100.000, category: 'customers',
        partyId: customer, safeId: world.cashSafeId);
    expect((await world.db.getPartyById(customer))!.balance, closeTo(400.000, 0.001));
  });

  test('supplier credit 1000.000 and payment 400.000 yields 600.000', () async {
    final supplier = await world.addSupplier('Supplier without discount');
    await world.db.adjustPartyBalance(supplier, 1000.000);
    await world.db.createPaymentVoucher(amount: 400.000, category: 'suppliers',
        partyId: supplier, safeId: world.cashSafeId);
    expect((await world.db.getPartyById(supplier))!.balance, closeTo(600.000, 0.001));
  });

  test('foreign-currency voucher adjusts the base amount', () async {
    final db = world.db;
    final customer = await world.addCustomer('Foreign currency customer');
    final currency = await db.into(db.currencies).insertReturning(
      CurrenciesCompanion.insert(code: 'USD', name: 'US Dollar', symbol: r'$',
          exchangeRate: const Value(2.000)),
    );
    await db.createReceiptVoucher(amount: 500.000, category: 'customers',
        partyId: customer, safeId: world.cashSafeId);
    final voucherId = await db.createPaymentVoucher(amount: 200.000,
        category: 'customers', partyId: customer, safeId: world.cashSafeId,
        currencyId: currency.id, paymentRate: 2.000, foreignAmount: 100.000);
    final voucher = await (db.select(db.safeTransactions)..where((t) => t.id.equals(voucherId))).getSingle();
    expect(voucher.currencyId, currency.id);
    expect(voucher.exchangeRate, closeTo(2.000, 0.001));
    expect(voucher.foreignAmount, closeTo(100.000, 0.001));
    expect((await db.getPartyById(customer))!.balance, closeTo(-300.000, 0.001));
  });

  test('excess refund flows to aging, statement and credit limit', () async {
    final db = world.db;
    final customer = await world.addCustomer('Credit limit customer');
    await (db.update(db.parties)..where((p) => p.id.equals(customer)))
        .write(const PartiesCompanion(creditLimit: Value(500.000)));
    await db.setSetting('credit_limit_policy', 'block');
    await db.createReceiptVoucher(amount: 500.000, category: 'customers',
        partyId: customer, safeId: world.cashSafeId);
    await db.createPaymentVoucher(amount: 800.000, category: 'customers',
        partyId: customer, safeId: world.cashSafeId);
    expect((await db.getPartyStatement(customer)).last.balance, closeTo(300.000, 0.001));
    final aging = await db.getArAgingReport(asOfDate: DateTime.now());
    final row = aging.singleWhere((r) => r.partyId == customer);
    expect(row.totalBalance, closeTo(300.000, 0.001));
    expect(row.bucket0_30 + row.bucket31_60 + row.bucket61_90 + row.bucket90Plus, 0.000);
    await enforceCreditLimit(db, partyId: customer, newCredit: 200.000,
        userId: null, isSupplier: false);
    await expectLater(enforceCreditLimit(db, partyId: customer, newCredit: 201.000,
        userId: null, isSupplier: false), throwsA(isA<CreditLimitExceededException>()));
  });

  test('party sync imports the host customer refund balance with its sign', () async {
    final host = world.db;
    final customer = await world.addCustomer('Synced customer');
    await host.createReceiptVoucher(amount: 500.000, category: 'customers',
        partyId: customer, safeId: world.cashSafeId);
    await host.createPaymentVoucher(amount: 200.000, category: 'customers',
        partyId: customer, safeId: world.cashSafeId);
    final hostParty = (await host.getPartyById(customer))!;
    expect(hostParty.balance, closeTo(-300.000, 0.001));
    final client = AppDatabase.forTesting();
    addTearDown(client.close);
    await PartySyncStrategy(client).syncFromJson({'parties': [{
      'globalId': hostParty.globalId, 'name': hostParty.name,
      'isCustomer': true, 'isSupplier': false, 'balance': hostParty.balance,
    }]});
    final pulled = await (client.select(client.parties)
          ..where((p) => p.globalId.equals(hostParty.globalId!))).getSingle();
    expect(pulled.balance, closeTo(-300.000, 0.001));
  });

  test('expense without party moves safe and leaves party balance unchanged', () async {
    final db = world.db;
    final customer = await world.addCustomer('Unrelated customer');
    await db.adjustPartyBalance(customer, 300.000);
    final before = (await (db.select(db.safes)..where((s) => s.id.equals(world.cashSafeId))).getSingle()).balance;
    final id = await db.createPaymentVoucher(amount: 100.000, category: 'expense', safeId: world.cashSafeId);
    final voucher = await (db.select(db.safeTransactions)..where((t) => t.id.equals(id))).getSingle();
    expect(voucher.partyId, isNull);
    expect((await (db.select(db.safes)..where((s) => s.id.equals(world.cashSafeId))).getSingle()).balance, closeTo(before - 100.000, 0.001));
    expect((await db.getPartyById(customer))!.balance, closeTo(300.000, 0.001));
    final journal = await (db.select(db.journalEntries)..where((e) => e.referenceType.equals('payment_voucher') & e.referenceId.equals(id))).getSingle();
    final lines = await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(journal.id))).get();
    final expenseAccount = (await db.getAccountByCode('6214'))!;
    expect(lines.singleWhere((l) => l.accountId == expenseAccount.id).debit, closeTo(100.000, 0.001));
    expect(lines.fold<double>(0, (sum, l) => sum + l.credit), closeTo(100.000, 0.001));
  });

  test('dual-role supplier payment preserves existing liability reduction', () async {
    final db = world.db;
    // P4-و: insertParty now refuses new dual-role parties; existing dual parties
    // stay valid, so simulate a legacy one by flipping the role directly.
    final dual = await db.insertParty(PartiesCompanion.insert(name: 'Dual-role party',
        isCustomer: const Value(true), isSupplier: const Value(false)));
    await (db.update(db.parties)..where((p) => p.id.equals(dual)))
        .write(const PartiesCompanion(isSupplier: Value(true)));
    await db.adjustPartyBalance(dual, 600.000);
    await db.createPaymentVoucher(amount: 400.000, category: 'suppliers',
        partyId: dual, safeId: world.cashSafeId);
    expect((await db.getPartyById(dual))!.balance, closeTo(200.000, 0.001));
  });

  test('non-customer party payment keeps prior negative balance delta', () async {
    final db = world.db;
    final party = await db.insertParty(PartiesCompanion.insert(name: 'Other beneficiary',
        isCustomer: const Value(false), isSupplier: const Value(false)));
    await db.adjustPartyBalance(party, 300.000);
    await db.createPaymentVoucher(amount: 100.000, discount: 10.000,
        category: 'other', partyId: party, safeId: world.cashSafeId);
    expect((await db.getPartyById(party))!.balance, closeTo(190.000, 0.001));
  });

  test('employee advance keeps party balance and debits the advance account', () async {
    final db = world.db;
    await world.grant(PermissionCodes.hrAdvancesManage);
    final employee = await db.into(db.employees).insert(EmployeesCompanion.insert(name: 'Employee'));
    final customer = await world.addCustomer('Unrelated customer');
    await db.adjustPartyBalance(customer, 300.000);
    final before = (await (db.select(db.safes)..where((s) => s.id.equals(world.cashSafeId))).getSingle()).balance;
    await db.createEmployeeAdvance(employeeId: employee, amount: 100.000,
        safeId: world.cashSafeId, userId: world.userId);
    final advance = (await db.listEmployeeAdvances(employeeId: employee)).single;
    final voucher = await (db.select(db.safeTransactions)..where((t) => t.id.equals(advance.safeTransactionId!))).getSingle();
    expect(voucher.partyId, isNull);
    final employeeRow = await db.customSelect('SELECT employee_id FROM safe_transactions WHERE id = ?', variables: [Variable<int>(voucher.id)]).getSingle();
    expect(employeeRow.data['employee_id'], employee);
    expect((await (db.select(db.safes)..where((s) => s.id.equals(world.cashSafeId))).getSingle()).balance, closeTo(before - 100.000, 0.001));
    expect((await db.getPartyById(customer))!.balance, closeTo(300.000, 0.001));
    final lines = await (db.select(db.journalEntryLines)..where((l) => l.entryId.equals(advance.journalEntryId!))).get();
    final advanceAccount = (await db.getAccountByCode('1146'))!;
    expect(lines.singleWhere((l) => l.accountId == advanceAccount.id).debit, closeTo(100.000, 0.001));
  });

  test('supplier payment and discount preserve credit-normal balance', () async {
    final supplier = await world.addSupplier('Supplier');
    await world.db.adjustPartyBalance(supplier, 1000.000);
    await world.db.createPaymentVoucher(amount: 400.000, discount: 10.000,
        category: 'suppliers', partyId: supplier, safeId: world.cashSafeId);
    expect((await world.db.getPartyById(supplier))!.balance, closeTo(590.000, 0.001));
  });
}
