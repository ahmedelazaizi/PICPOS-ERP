// ح11: مطابقةُ التقارير للأستاذ — مرتجعٌ بنقاط ولاء، ووعاءُ ضريبة المشتريات،
// وحذفُ مصروفٍ في شهرٍ لاحق.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/datasets/cash/cash_sources.dart';
import 'package:picpos_erp/data/reporting/datasets/sales/sales_queries.dart';
import 'package:picpos_erp/data/reporting/datasets/sales/sales_returns.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

void defineRev3ReportCases({
  required Future<AppDatabase> Function() open,
  required Future<void> Function() close,
}) {
  late AppDatabase db;
  late int userId;

  setUp(() async {
    db = await open();
    await db.syncDefaultAccounts();
    userId = (await db.select(db.users).get())
        .firstWhere((u) => u.username == 'admin')
        .id;
  });
  tearDown(() => close());

  Future<int> byCode(String code) async => (await db.getAccountByCode(code))!.id;
  Future<int> byPurpose(String purpose) async =>
      (await db.accountingDao.getLeafAccountByPurpose(purpose))!.id;

  test('مرتجعٌ كامل لبيعٍ بنقاط: التقرير يردّ 90.000 المدفوعة لا 100.000',
      () async {
    final warehouse = (await db.getDefaultWarehouse())!.id;
    final product = await db.insertProduct(ProductsCompanion.insert(
        code: 'REV3-LOY',
        name: 'rev3 loy',
        salePrice: const Value(100),
        trackInventory: const Value(false)));
    final invoice = await db.createSalesInvoice(
      invoiceNumber: 'REV3-LOY-1',
      warehouseId: warehouse,
      userId: userId,
      subtotal: 100,
      discount: 10,
      tax: 0,
      total: 90,
      paid: 90,
      paymentMethod: 'cash',
      items: [
        SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: product,
            quantity: 1,
            unitPrice: 100,
            total: 100),
      ],
    );
    // The entry the return poster writes: returns carry the points share.
    await db.accountingDao.createJournalEntry(
      description: 'rev3 loyalty return',
      date: DateTime.now(),
      referenceType: 'sales_return',
      referenceId: invoice,
      lines: [
        JournalLine(accountId: await byPurpose('sales_return'), debit: 100),
        JournalLine(
            accountId: await byPurpose('loyalty_liability'), credit: 10),
        JournalLine(accountId: await byCode('1111'), credit: 90),
      ],
    );

    final now = DateTime.now();
    final events = await SalesReturns(SalesQueries(db)).between(
        now.subtract(const Duration(days: 1)), now.add(const Duration(days: 1)),
        withLines: false);
    expect(events.single.total, 90000);
  });

  test('وعاءُ ضريبة المشتريات يشمل شراءَ الخامات', () async {
    final raw = await db.into(db.accounts).insert(AccountsCompanion.insert(
        code: '11399',
        name: 'خامات rev3',
        accountType: 'asset',
        accountNature: const Value('detail'),
        isSystem: const Value(false)));
    await db.accountingDao.createJournalEntry(
      description: 'rev3 raw purchase',
      date: DateTime.now(),
      referenceType: 'purchase',
      referenceId: 900001,
      lines: [
        JournalLine(accountId: raw, debit: 1000000),
        JournalLine(accountId: await byPurpose('input_vat'), debit: 160000),
        JournalLine(accountId: await byPurpose('payables'), credit: 1160000),
      ],
    );
    final now = DateTime.now();
    final report = await db.getTaxReport(
        now.subtract(const Duration(days: 1)), now.add(const Duration(days: 1)));
    expect(report['purchaseTax'], 160000);
    expect(report['purchaseTotalExclTax'], 1000000);
  });

  test('مصروفٌ حُذف في شهرٍ لاحق يبقى في شهره ويُعكس في شهر الحذف', () async {
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1, 15);
    final category = await db.createExpenseCategory(name: 'rev3 كهرباء');
    final expense = await db.recordAndPostOperationalExpense(
        categoryId: category,
        amount: 40,
        expenseDate: lastMonth,
        description: 'rev3',
        expenseAccountCode: '6214',
        userId: userId,
        paymentMethod: 'cash');
    final expenseId = (await db.select(db.opExpenses).get()).single.id;
    expect(expense, isNotNull);

    Future<num> reported(DateTime from, DateTime to) async {
      final result = await LocalReportEngine(db,
              environment: ReportEnvironment(
                  isLite: false,
                  featureEnabled: (_) => true,
                  eInvoicePlatform: null),
              sources: cashReportSources(db))
          .run(
        ReportRequest(
            reportId: 'cb_expenses',
            period: ReportPeriod(from, to),
            allRows: true),
        access: ReportAccess(can: (_) => true, allowedBranchIds: null),
      );
      return result.kpis['expenses_amount'] ?? 0;
    }

    final before = await reported(
        DateTime(lastMonth.year, lastMonth.month), lastMonth.add(
            const Duration(days: 1)));
    expect(before, 40000);

    await OperationalExpensesDao(db).deleteExpense(expenseId);

    expect(
        await reported(DateTime(lastMonth.year, lastMonth.month),
            lastMonth.add(const Duration(days: 1))),
        40000);
    final today = DateTime(now.year, now.month, now.day);
    expect(await reported(today, today), -40000);
    expect(await reported(DateTime(lastMonth.year, lastMonth.month), today), 0);
  });
}
