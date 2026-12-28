// بيانات اختبارات محرك تقارير المبيعات، على المحرّكين.
import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/datasets/sales/sales_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

typedef Line = ({
  int product,
  double qty,
  double total,
  double tax,
  double cost,
});

class ReportingFixture {
  ReportingFixture(this.db);

  final AppDatabase db;
  late final int user;
  late final int product;

  LocalReportEngine get engine => LocalReportEngine(
        db,
        environment: ReportEnvironment(
          isLite: false,
          featureEnabled: (_) => true,
          eInvoicePlatform: null,
        ),
        sources: salesReportSources(db),
      );

  Future<void> seed() async {
    await db.syncDefaultAccounts();
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'دور ت2', isSystemRole: const Value(false)));
    user = await db.createUser(
        username: 'rp2_user',
        password: 'pw-rp2-Q7x',
        displayName: 'ت2',
        roleId: role);
    product = await newProduct('RP2-1');
  }

  Future<int> newProduct(String code, {int? category}) =>
      db.into(db.products).insert(ProductsCompanion.insert(
          code: code, name: 'صنف $code', categoryId: Value(category)));

  Future<int> branch(String name) =>
      db.into(db.branches).insert(BranchesCompanion.insert(name: name));

  Future<int> warehouse(String name, int? branchId) => db
      .into(db.warehouses)
      .insert(WarehousesCompanion.insert(name: name, branchId: Value(branchId)));

  Future<int> customer(String name) => db.into(db.parties).insert(
      PartiesCompanion.insert(name: name, isCustomer: const Value(true)));

  /// فاتورة بأسطرها كما هي، بلا قيد.
  Future<int> invoice(
    String number,
    int warehouse,
    DateTime at, {
    required double total,
    double tax = 0,
    double cost = 0,
    double discount = 0,
    double? paid,
    double cash = 0,
    double bank = 0,
    String method = 'cash',
    String status = 'completed',
    String? saleType,
    int? customerId,
    List<Line>? lines,
  }) async {
    final id = await db.into(db.salesInvoices).insert(
          SalesInvoicesCompanion.insert(
            invoiceNumber: number,
            warehouseId: warehouse,
            userId: user,
            invoiceDate: at,
            customerId: Value(customerId),
            subtotal: Value(total - tax + discount),
            discount: Value(discount),
            tax: Value(tax),
            total: Value(total),
            paid: Value(paid ?? total),
            cashPaid: Value(cash),
            bankPaid: Value(bank),
            paymentMethod: Value(method),
            status: Value(status),
            saleType: Value.absentIfNull(saleType),
          ),
        );
    final rows = lines ??
        [(product: product, qty: 10.0, total: total, tax: tax, cost: cost)];
    for (final line in rows) {
      await db.into(db.salesInvoiceItems).insert(
            SalesInvoiceItemsCompanion.insert(
              invoiceId: id,
              productId: line.product,
              quantity: line.qty,
              unitPrice: line.total / line.qty,
              total: line.total,
              taxAmount: Value(line.tax),
              costPrice: Value(line.cost / line.qty),
              quantityInBase: const Value(1),
            ),
          );
    }
    return id;
  }

  Future<Account> account(String purpose) async => (await db.getAccountByCode(
      await db.accountingDao.getMappedAccountCode(
          purpose, AccountingDao.accountPurposes[purpose]!)))!;

  /// مرتجع بلا مستند كما يكتبه مساره: سند خزينة وحركة مخزون وقيد.
  Future<void> looseReturn(
    int invoiceId,
    int warehouse,
    DateTime at, {
    required double exTax,
    required double tax,
    required double cost,
    required double quantity,
  }) async {
    final safe = await db
        .into(db.safes)
        .insert(SafesCompanion.insert(name: 'صندوق ت2 $invoiceId'));
    await db.into(db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            safeId: safe,
            transactionType: 'payment',
            voucherNumber: 'SRET-RP2-$invoiceId',
            amount: exTax + tax,
            balanceAfter: 0,
            category: 'sales_return',
            referenceType: const Value('sales_return'),
            referenceId: Value(invoiceId),
            userId: Value(user),
            createdAt: Value(at),
          ),
        );
    await db.into(db.stockMovements).insert(
          StockMovementsCompanion.insert(
            productId: product,
            warehouseId: warehouse,
            movementType: 'return',
            quantity: quantity,
            unitCost: Value(cost / quantity),
            balanceAfter: 0,
            referenceType: const Value('sales_return'),
            referenceId: Value(invoiceId),
            createdAt: Value(at),
          ),
        );
    Future<int> id(String purpose) async => (await account(purpose)).id;
    await db.accountingDao.createJournalEntry(
      description: 'مرتجع ت2',
      date: at,
      referenceType: 'sales_return',
      referenceId: invoiceId,
      lines: [
        JournalLine(accountId: await id('sales_return'), debit: exTax),
        JournalLine(accountId: await id('output_vat'), debit: tax),
        JournalLine(accountId: await id('cash'), credit: exTax + tax),
        JournalLine(accountId: await id('inventory'), debit: cost),
        JournalLine(accountId: await id('cogs'), credit: cost),
      ],
    );
  }

  Future<ReportResult> run(
    String reportId,
    DateTime from,
    DateTime to, {
    Map<String, Object> filters = const {},
    List<String>? groupBy,
    List<String>? columns,
    List<ReportSort>? sort,
    List<String> subtotalBy = const [],
    String? search,
    int page = 1,
    bool allRows = false,
    bool Function(String)? can,
    Set<int>? branches,
  }) =>
      engine.run(
        ReportRequest(
          reportId: reportId,
          period: ReportPeriod(from, to),
          filters: filters,
          groupBy: groupBy,
          columns: columns,
          sort: sort,
          subtotalBy: subtotalBy,
          search: search,
          page: page,
          allRows: allRows,
        ),
        access: ReportAccess(
            can: can ?? (_) => true, allowedBranchIds: branches),
      );
}
