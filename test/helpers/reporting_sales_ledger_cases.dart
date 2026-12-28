// «ت2» — المطابقة مع الأستاذ بالفلس، بمسارات البيع والمرتجع والإلغاء الحقيقية.
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';
import 'package:picpos_erp/data/repositories/drift_accounting_repository.dart';
import 'package:picpos_erp/data/repositories/inventory_repository_impl.dart';
import 'package:picpos_erp/data/repositories/returns_repository_impl.dart';
import 'package:picpos_erp/domain/models/sales_return_refund_split.dart';
import 'package:picpos_erp/domain/repositories/audit_repository_interface.dart';
import 'package:picpos_erp/domain/repositories/i_products_repository.dart';
import 'package:picpos_erp/domain/repositories/parties_repository.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/domain/repositories/treasury_repository.dart';
import 'package:picpos_erp/services/accounting_service.dart';

import 'reporting_sales_fixture.dart';

void reportingSalesLedgerCases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late ReportingFixture f;
  late AccountingService accounting;
  late int warehouse, customer, a, b;
  var seq = 0;

  final today = DateTime.now();
  final from = DateTime(today.year, today.month, today.day - 1);
  final to = DateTime(today.year, today.month, today.day + 1);

  setUpAll(() async {
    DiagnosticLogger.enableTestMode();
    db = await boot();
    f = ReportingFixture(db);
    await f.seed();
    accounting = AccountingService(DriftAccountingRepository(db), _Parties(),
        _Treasury(), _Products(), InventoryRepositoryImpl(db), _Settings(),
        _Audit());
    warehouse = (await db.getDefaultWarehouse())!.id;
    customer = await f.customer('عميل الأستاذ');
    Future<int> stocked(String code, double cost) async {
      final id = await db.insertProduct(ProductsCompanion.insert(
          code: code,
          name: code,
          costPrice: Value(cost),
          trackInventory: const Value(true)));
      await db.adjustStock(
          productId: id, warehouseId: warehouse, quantity: 100, type: 'in');
      return id;
    }

    a = await stocked('L-A', 0.3337);
    b = await stocked('L-B', 1.111);
  });

  tearDownAll(() => dispose());

  /// فاتورة آجلة بمسار الإنشاء الحقيقي (قيدها معه): سطران بضريبة 16٪ وكسور.
  Future<int> sale({double discount = 0}) {
    final net = 3 * 1.235 + 2 * 2.345 - discount;
    final tax = double.parse((net * 0.16).toStringAsFixed(3));
    final total = double.parse((net + tax).toStringAsFixed(3));
    final lineTax = double.parse((tax / 2).toStringAsFixed(3));
    return db.createSalesInvoice(
      invoiceNumber: 'L-${seq++}',
      warehouseId: warehouse,
      userId: f.user,
      customerId: customer,
      subtotal: double.parse((net + discount).toStringAsFixed(3)),
      discount: discount,
      tax: tax,
      total: total,
      paid: 0,
      paymentMethod: 'credit',
      items: [
        for (final line in [(a, 3.0, 1.235, lineTax), (b, 2.0, 2.345, tax - lineTax)])
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: line.$1,
            quantity: line.$2,
            unitPrice: line.$3,
            total: double.parse((line.$2 * line.$3 + line.$4).toStringAsFixed(3)),
            taxAmount: Value(double.parse(line.$4.toStringAsFixed(3))),
          ),
      ],
    );
  }

  Future<void> giveBack(int invoiceId, double qty, {bool damaged = false}) async {
    final invoice = (await db.getSalesInvoiceById(invoiceId))!;
    final item = (await db.getSalesInvoiceItems(invoiceId))
        .firstWhere((i) => i.productId == a);
    final ok = await ReturnsRepositoryImpl(db, accounting).processSalesReturn(
      invoice: invoice,
      returnQuantities: {item.id: qty},
      productCache: {a: (await db.getProductById(a))!.toEntity()},
      userId: f.user,
      userName: 'ت2',
      isFullReturn: false,
      isDamaged: damaged,
      permissionsPreVerified: true,
      refundMode: ReturnRefundMode.deferred,
    );
    expect(ok, isTrue);
  }

  /// صافي حسابات الأستاذ بالوحدات الصغرى، بلا معرفة بالمحرك.
  Future<({int sales, int vat, int cost})> ledger() async {
    Future<String> code(String purpose) => db.accountingDao.getMappedAccountCode(
        purpose, AccountingDao.accountPurposes[purpose]!);
    final rows = await db.customSelect(
      'SELECT a.code AS code, a.account_type AS t, jel.debit AS d, '
      'jel.credit AS c FROM journal_entry_lines jel '
      'JOIN journal_entries je ON je.id = jel.entry_id '
      'JOIN accounts a ON a.id = jel.account_id '
      'WHERE je.is_deleted = ${db.sqlBool(false)} '
      'AND je.is_posted = ${db.sqlBool(true)}',
    ).get();
    final vat = await code('output_vat');
    final costCodes = {await code('cogs'), await code('inventory_shrinkage')};
    var sales = 0, tax = 0, cost = 0;
    for (final r in rows) {
      int minor(String k) => ((r.data[k] as num).toDouble() * 1000).round();
      final debit = minor('d'), credit = minor('c');
      if (r.data['code'] == vat) {
        tax += credit - debit;
      } else if (costCodes.contains(r.data['code'])) {
        cost += debit - credit;
      } else if (r.data['t'] == 'revenue' || r.data['t'] == 'contra_revenue') {
        sales += credit - debit;
      }
    }
    return (sales: sales, vat: tax, cost: cost);
  }

  Future<void> expectMatchesLedger() async {
    final books = await ledger();
    final profit = await f.run('gross_profit_report', from, to);
    final summary = await f.run('sales_summary', from, to);
    final items = await f.run('profit_by_item', from, to);

    expect(profit.kpis['net_sales'], books.sales);
    expect(summary.kpis['net_sales_tax'], books.vat);
    expect(profit.kpis['sales_cost'], books.cost);
    expect(profit.kpis['gross_profit'], books.sales - books.cost);
    // الأسطر توزّع المبالغ نفسها بلا فلس زائد.
    expect(items.totals['line_net_sales'], books.sales);
    expect(items.totals['sales_cost'], books.cost);
  }

  test('البيع: الصافي والضريبة والتكلفة = الأستاذ', () async {
    await sale();
    await sale(discount: 0.5);
    await sale();

    await expectMatchesLedger();
  });

  test('المرتجع الجزئي والتالف بلا مستند = الأستاذ', () async {
    final first = await sale();
    await giveBack(first, 1);
    await giveBack(first, 1);
    await giveBack(await sale(), 2, damaged: true);

    await expectMatchesLedger();
    final returns = await f.run('sales_returns', from, to);
    expect(returns.kpis['returns_count'], 3);
    final items = await f.run('sales_by_item', from, to);
    expect(items.totals['returned_quantity'], 4);
  });

  test('إلغاء المرتجع يعيده من الأرقام كما يعيده الأستاذ', () async {
    final id = await sale();
    await giveBack(id, 2);
    await accounting.cancelSalesReturn(
      invoice: (await db.getSalesInvoiceById(id))!,
      userId: f.user,
      userName: 'ت2',
    );

    await expectMatchesLedger();
    final returns = await f.run('sales_returns', from, to);
    expect(returns.kpis['returns_count'], 3);
  });

  test('مرتجعان على فاتورة ثم إلغاء: الكميات كحركة المخزون', () async {
    final id = await sale();
    await giveBack(id, 1);
    await giveBack(id, 2);
    await accounting.cancelSalesReturn(
      invoice: (await db.getSalesInvoiceById(id))!,
      userId: f.user,
      userName: 'ت2',
    );

    await expectMatchesLedger();
    final stock = await db.customSelect(
      'SELECT movement_type AS t, quantity AS q FROM stock_movements '
      "WHERE (movement_type = 'return' AND reference_type = 'sales_return') "
      "OR (movement_type = 'return_cancel' "
      "AND reference_type = 'return_cancel')",
    ).get();
    final moved = stock.fold<double>(
        0,
        (sum, r) =>
            sum +
            (r.data['t'] == 'return' ? 1 : -1) *
                (r.data['q'] as num).toDouble().abs());
    final items = await f.run('sales_by_item', from, to);
    expect(items.totals['returned_quantity'], moved);
  });

  test('مستند المرتجع (البيع السريع) وإلغاؤه = الأستاذ', () async {
    Future<int> document(int? original, double qty) => db.createSalesInvoice(
          invoiceNumber: 'RET-${seq++}',
          warehouseId: warehouse,
          userId: f.user,
          customerId: customer,
          subtotal: qty * 1.235,
          discount: 0,
          tax: 0,
          total: double.parse((qty * 1.235).toStringAsFixed(3)),
          paid: 0,
          paymentMethod: 'credit',
          saleType: 'return',
          notes: original == null ? null : 'Return for invoice #$original',
          items: [
            SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: a,
              quantity: qty,
              unitPrice: 1.235,
              total: double.parse((qty * 1.235).toStringAsFixed(3)),
            ),
          ],
        );
    await document(null, 1);
    final original = await sale();
    await document(original, 2);

    await expectMatchesLedger();
    final before = await f.run('sales_returns', from, to);

    await accounting.cancelSalesReturn(
      invoice: (await db.getSalesInvoiceById(original))!,
      userId: f.user,
      userName: 'ت2',
    );

    await expectMatchesLedger();
    final after = await f.run('sales_returns', from, to);
    expect(after.kpis['returns_count'], before.kpis['returns_count']! - 1);
  });

  test('وصفة بقيدها الحقيقي: تكلفة التقرير = الأستاذ', () async {
    final meal = await db.insertProduct(ProductsCompanion.insert(
        code: 'L-MEAL', name: 'وجبة', trackInventory: const Value(false)));
    final line = (await db.createSalesInvoice(
      invoiceNumber: 'L-BOM',
      warehouseId: warehouse,
      userId: f.user,
      customerId: customer,
      subtotal: 9,
      discount: 0,
      tax: 0,
      total: 9,
      paid: 0,
      paymentMethod: 'credit',
      deferAutoPost: true,
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: meal,
          quantity: 3,
          unitPrice: 3,
          total: 9,
        ),
      ],
    ));
    final item = (await db.getSalesInvoiceItems(line)).single;
    final bom = await db.into(db.billOfMaterials).insert(
        BillOfMaterialsCompanion.insert(
            finishedProductId: meal, bomCode: 'L-BOM'));
    for (final (raw, qty, cost) in [(a, 0.7, 0.3337), (b, 0.35, 1.1115)]) {
      await db.into(db.saleBomConsumptions).insert(
            SaleBomConsumptionsCompanion.insert(
              saleInvoiceId: line,
              saleInvoiceItemId: item.id,
              bomId: bom,
              rawMaterialId: raw,
              consumedQty: qty,
              unitCostAtSale: cost,
              warehouseId: warehouse,
              globalId: 'l-bom-$raw',
            ),
          );
    }
    await db.autoPostCreditSale((await db.getSalesInvoiceById(line))!);

    await expectMatchesLedger();
  });

  test('المتبقي كما تقرؤه قائمة الفواتير', () async {
    final r = await f.run('sales_main', from, to, allRows: true);
    final open = await db.getOpenRemainingForInvoices(
        [for (final row in r.rows) row['document.id']! as int],
        supplier: false);

    for (final row in r.rows) {
      expect(row['sales_remaining'],
          (open[row['document.id']]! * 1000).round());
    }
  });
}

class _Parties implements IPartiesRepository {
  // رصيد الطرف ليس من الأستاذ؛ يكفي قبول تسويته عند الإلغاء.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Products implements IProductRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Settings implements ISettingsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}

class _Audit implements IAuditRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<int>.value(0);
}

class _Treasury implements ITreasuryRepository {
  @override
  Future<List<Map<String, dynamic>>> getSafeAccountsForReference(
          String referenceType, int referenceId) async =>
      [];

  /// لا حركات نقد: المرتجع هنا مؤجَّل الرد.
  @override
  Future<List<TransactionData>> getTransactionsByReference(
          String referenceType, int referenceId) async =>
      [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Stub: ${invocation.memberName}');
}
