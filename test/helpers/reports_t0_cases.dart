// «ت0» — بياناتُ القبول «ن» واختباراتُ أرقامها، على المحرّكَين (SQLite وPostgreSQL).
//
// ثماني فواتير (ضريبة ٧٪ وتكلفة ٦٠٪ من قبل الضريبة)، وملغاةٌ 535.000، ومرتجعٌ
// بلا مستندٍ على 100458 بـ144.450 (منها ضريبة 9.450) وتكلفتُه 81.000.
//
// كلُّ مجموعةٍ خارج «ن» تقع في شهرٍ آخر كي لا تغيّر أرقامها.
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';

const _eps = 0.0005;

void reportsT0Cases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late int user;
  late int product;
  late int mainBranch, irbid, zarqa;
  late int mainSecondWh, irbidWh, zarqaWh;

  final from = DateTime(2026, 12);
  final to = DateTime(2026, 12, 31, 23, 59, 59);

  Future<int> invoice(
    String number,
    int warehouse, {
    required double total,
    required double tax,
    required double cost,
    int? branch,
    DateTime? at,
    String status = 'completed',
    String? saleType,
    double discount = 0,
    int? productId,
    int? original,
  }) async {
    final id = await db.into(db.salesInvoices).insert(
          SalesInvoicesCompanion.insert(
            invoiceNumber: number,
            warehouseId: warehouse,
            userId: user,
            invoiceDate: at ?? DateTime(2026, 12, 10, 12),
            branchId: Value(branch),
            subtotal: Value(total - tax + discount),
            discount: Value(discount),
            tax: Value(tax),
            total: Value(total),
            status: Value(status),
            saleType: Value.absentIfNull(saleType),
            originalInvoiceId: Value(original),
          ),
        );
    await db.into(db.salesInvoiceItems).insert(
          SalesInvoiceItemsCompanion.insert(
            invoiceId: id,
            productId: productId ?? product,
            quantity: 10,
            unitPrice: total / 10,
            total: total,
            taxAmount: Value(tax),
            costPrice: Value(cost / 10),
            quantityInBase: const Value(1),
          ),
        );
    return id;
  }

  Future<int> newProduct(String code) => db.into(db.products).insert(
        ProductsCompanion.insert(code: code, name: 'صنف $code'),
      );

  Future<Account> account(String purpose) async => (await db.getAccountByCode(
      await db.accountingDao.getMappedAccountCode(
          purpose, AccountingDao.accountPurposes[purpose]!)))!;

  setUpAll(() async {
    db = await boot();
    final role = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'دور ت0', isSystemRole: const Value(false)));
    user = await db.createUser(
        username: 't0_user', password: 'pw-t0', displayName: 'ت0', roleId: role);
    product = await newProduct('T0-1');

    Future<int> branch(String name) =>
        db.into(db.branches).insert(BranchesCompanion.insert(name: name));
    Future<int> warehouse(String name, int branchId, {bool isDefault = false}) =>
        db.into(db.warehouses).insert(WarehousesCompanion.insert(
            name: name,
            branchId: Value(branchId),
            isDefault: Value(isDefault)));
    mainBranch = await branch('ت0 الرئيسي');
    irbid = await branch('ت0 إربد');
    zarqa = await branch('ت0 الزرقاء');
    final mainWh = await warehouse('م١', mainBranch, isDefault: true);
    mainSecondWh = await warehouse('م٢', mainBranch);
    irbidWh = await warehouse('إ١', irbid, isDefault: true);
    zarqaWh = await warehouse('ز١', zarqa); // بلا مخزنٍ افتراضيّ

    final returned = await invoice('100458', mainWh,
        total: 1444.5, tax: 94.5, cost: 810, status: 'partial_return');
    await invoice('100451', mainSecondWh,
        total: 1605, tax: 105, cost: 900, branch: mainBranch);
    await invoice('100452', mainSecondWh, total: 1433.8, tax: 93.8, cost: 804);
    await invoice('100457', irbidWh, total: 877.4, tax: 57.4, cost: 492);
    await invoice('100453', irbidWh,
        total: 1225.15, tax: 80.15, cost: 687, branch: irbid);
    await invoice('100454', irbidWh, total: 1070, tax: 70, cost: 600);
    await invoice('100455', zarqaWh, total: 963, tax: 63, cost: 540);
    await invoice('100456', zarqaWh, total: 652.7, tax: 42.7, cost: 366);
    await invoice('100459', mainWh,
        total: 535, tax: 35, cost: 300, status: 'cancelled');

    final returnedAt = DateTime(2026, 12, 12, 9);
    final safe = await db
        .into(db.safes)
        .insert(SafesCompanion.insert(name: 'صندوق ت0'));
    await db.into(db.safeTransactions).insert(
          SafeTransactionsCompanion.insert(
            safeId: safe,
            transactionType: 'payment',
            voucherNumber: 'SRET-T0',
            amount: 144.45,
            balanceAfter: 0,
            category: 'sales_return',
            referenceType: const Value('sales_return'),
            referenceId: Value(returned),
            createdAt: Value(returnedAt),
          ),
        );
    await db.into(db.stockMovements).insert(
          StockMovementsCompanion.insert(
            productId: product,
            warehouseId: mainWh,
            movementType: 'return',
            quantity: 1,
            unitCost: const Value(81),
            balanceAfter: 0,
            referenceType: const Value('sales_return'),
            referenceId: Value(returned),
            createdAt: Value(returnedAt),
          ),
        );
    final cogs = await account('cogs');
    final inventory = await account('inventory');
    await db.accountingDao.createJournalEntry(
      description: 'عكس تكلفة مرتجع ت0',
      date: returnedAt,
      referenceType: 'sales_return',
      referenceId: returned,
      lines: [
        JournalLine(accountId: inventory.id, debit: 81),
        JournalLine(accountId: cogs.id, credit: 81),
      ],
    );
  });

  tearDownAll(() => dispose());

  test('أداء الفروع صافٍ بعد المرتجع وبلا ملغاة ومن كلِّ مخازن الفرع', () async {
    final results = [
      for (final b in [mainBranch, irbid, zarqa])
        await db.getBranchSalesSummary(b, from: from, to: to),
    ];

    expect([for (final r in results) r.totalSales],
        [4338.85, 3172.55, 1615.7]);
    expect(results.fold<double>(0, (s, r) => s + r.totalSales),
        closeTo(9127.1, _eps));
    expect([for (final r in results) r.invoiceCount], [3, 3, 2]);
    expect(results.first.grossSales, 4483.3);
    expect(results.first.averageInvoiceValue, closeTo(4483.3 / 3, _eps));
    expect([for (final r in results) r.totalProfit], [1622, 1186, 604]);
  });

  test('الاتجاه الشهري يطرح المرتجع من المبيعات والتكلفة', () async {
    final row =
        (await db.getMonthlyPerformanceSeries(from: from, to: to)).single;

    expect(row['ym'], '2026-12');
    expect(row['net_sales'] as double, closeTo(9127.1, _eps));
    expect(row['net_sales_ex_tax'] as double, closeTo(8530, _eps));
    expect(row['cogs'] as double, closeTo(5118, _eps));
    expect(row['invoice_count'], 8);
  });

  test('ربح الأصناف والتصنيفات يطرح المرتجع بلا مستند', () async {
    final products = await db.getProductProfitReport(from: from, to: to);
    final categories = await db.getCategoryProfitReport(from: from, to: to);

    expect(products.single.totalSales, closeTo(8530, _eps));
    expect(products.single.totalCost, closeTo(5118, _eps));
    expect(products.single.quantity, closeTo(79, _eps));
    expect(categories.single.totalSales, closeTo(8530, _eps));
    expect(categories.single.profit, closeTo(3412, _eps));
  });

  test('تكلفة الوصفة تدخل ربح التقارير كما تدخل الأستاذ', () async {
    final meal = await newProduct('T0-BOM');
    final raw = await newProduct('T0-RAW');
    final sale = await invoice('100600', irbidWh,
        total: 2.5,
        tax: 0,
        cost: 0,
        productId: meal,
        at: DateTime(2026, 11, 5, 12));
    final line = await (db.select(db.salesInvoiceItems)
          ..where((i) => i.invoiceId.equals(sale)))
        .getSingle();
    final bom = await db.into(db.billOfMaterials).insert(
        BillOfMaterialsCompanion.insert(
            finishedProductId: meal, bomCode: 'T0-BOM'));
    await db.into(db.saleBomConsumptions).insert(
          SaleBomConsumptionsCompanion.insert(
            saleInvoiceId: sale,
            saleInvoiceItemId: line.id,
            bomId: bom,
            rawMaterialId: raw,
            consumedQty: 2,
            unitCostAtSale: 0.5,
            warehouseId: irbidWh,
            globalId: 't0-bom-1',
          ),
        );
    final start = DateTime(2026, 11);
    final end = DateTime(2026, 11, 30, 23, 59, 59);

    final product = (await db.getProductProfitReport(from: start, to: end));
    final analytics = await db.getSalesAnalytics(start, end);

    expect(product.single.profit, closeTo(1.5, _eps));
    expect(analytics.totalCOGS, closeTo(1, _eps));
  });

  test('خصم رأس الفاتورة يُطرح من ربح الأصناف', () async {
    await invoice('100700', irbidWh,
        total: 9, tax: 0, cost: 3, discount: 1, at: DateTime(2026, 10, 5, 12));
    // السطرُ نفسُه بقيمته قبل خصم الرأس.
    await db.customUpdate(
      'UPDATE sales_invoice_items SET total = 10 WHERE invoice_id IN '
      "(SELECT id FROM sales_invoices WHERE invoice_number = '100700')",
      updates: {db.salesInvoiceItems},
    );

    final row = (await db.getProductProfitReport(
            from: DateTime(2026, 10), to: DateTime(2026, 10, 31, 23, 59, 59)))
        .single;

    expect(row.totalSales, closeTo(9, _eps));
    expect(row.profit, closeTo(6, _eps));
  });

  test('مستندُ مرتجعٍ مربوطٌ بأصله يُطرح من ربح الصنف', () async {
    final at = DateTime(2026, 8, 5, 12);
    final sale =
        await invoice('100750', irbidWh, total: 100, tax: 0, cost: 60, at: at);
    await invoice('100751', irbidWh,
        total: 20,
        tax: 0,
        cost: 12,
        at: at,
        saleType: 'return',
        original: sale);

    final row = (await db.getProductProfitReport(
            from: DateTime(2026, 8), to: DateTime(2026, 8, 31, 23, 59, 59)))
        .single;

    expect(row.totalSales, closeTo(80, _eps));
    expect(row.totalCost, closeTo(48, _eps));
  });

  test('خصم مستند المرتجع لا يُنقص وعاء ضريبة المبيعات', () async {
    final at = DateTime(2026, 9, 5, 12);
    await invoice('100800', irbidWh,
        total: 95, tax: 0, cost: 50, discount: 5, at: at);
    await invoice('100801', irbidWh,
        total: 47, tax: 0, cost: 25, discount: 3, at: at, saleType: 'return');

    final report = await db.getTaxReport(
        DateTime(2026, 9), DateTime(2026, 9, 30, 23, 59, 59));

    expect(report['salesTotalExclTax'], closeTo(-5, _eps));
  });

  test('بيعُ 01:30 يوم 27 يقع في يوم 27 وشهره بتوقيت الجهاز', () async {
    await invoice('100900', zarqaWh,
        total: 7, tax: 0, cost: 1, at: DateTime(2027, 1, 27, 1, 30));
    await invoice('100901', zarqaWh,
        total: 3, tax: 0, cost: 1, at: DateTime(2027, 3, 1, 1, 30));

    final days = await db.getDailySalesForRange(
        from: DateTime(2027, 1), to: DateTime(2027, 1, 31));
    final months = await db.getMonthlyPerformanceSeries(
        from: DateTime(2027, 2), to: DateTime(2027, 3, 31));

    expect([for (final d in days) d.date], ['2027-01-27']);
    expect([for (final m in months) m['ym']], ['2027-03']);
  });
}
