// «ت2» — قبول محرك تقارير المبيعات بأرقام الخطة، على المحرّكين.
//
// «ن»: ثماني فواتير (ضريبة 7٪ وتكلفة 60٪ من قبل الضريبة)، وملغاة 535.000،
// ومرتجع على 100458 بـ135.000 + 9.450 وتكلفته 81.000؛ و100458 بثلاثة أسطر
// ودفعتين. وكل مجموعة أخرى في شهر آخر.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import 'reporting_sales_fixture.dart';

void reportingSalesCases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late ReportingFixture f;
  late int main, irbid, zarqa, mainWh, irbidWh, zarqaWh;

  final from = DateTime(2026, 12);
  final to = DateTime(2026, 12, 31);

  // فلترُ مركز التكلفة من «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  setUpAll(() async {
    db = await boot();
    f = ReportingFixture(db);
    await f.seed();
    main = await f.branch('ت2 الرئيسي');
    irbid = await f.branch('ت2 إربد');
    zarqa = await f.branch('ت2 الزرقاء');
    mainWh = await f.warehouse('ت2 م', main);
    irbidWh = await f.warehouse('ت2 إ', irbid);
    zarqaWh = await f.warehouse('ت2 ز', zarqa);

    final at = DateTime(2026, 12, 10, 12);
    final Line third =
        (product: f.product, qty: 10, total: 481.5, tax: 31.5, cost: 270);
    final returned = await f.invoice('100458', mainWh, at,
        total: 1444.5,
        tax: 94.5,
        method: 'multiple',
        cash: 1000,
        bank: 444.5,
        status: 'partial_return',
        lines: [third, third, third]);
    Future<void> sale(String n, int wh, double total, double tax, double cost) =>
        f.invoice(n, wh, at, total: total, tax: tax, cost: cost);
    await sale('100451', mainWh, 1605, 105, 900);
    await sale('100452', mainWh, 1433.8, 93.8, 804);
    await sale('100457', irbidWh, 877.4, 57.4, 492);
    await sale('100453', irbidWh, 1225.15, 80.15, 687);
    await sale('100454', irbidWh, 1070, 70, 600);
    await sale('100455', zarqaWh, 963, 63, 540);
    await sale('100456', zarqaWh, 652.7, 42.7, 366);
    await f.invoice('100459', mainWh, at,
        total: 535, tax: 35, cost: 300, status: 'cancelled');
    await f.looseReturn(returned, mainWh, DateTime(2026, 12, 12, 9),
        exTax: 135, tax: 9.45, cost: 81, quantity: 1);
  });

  tearDownAll(() => dispose());

  test('«ن»: الإجمالي والضريبة والعدد والمتوسط من الفواتير', () async {
    final r = await f.run('sales_main', from, to);

    expect(r.kpis, {
      'sales_total': 9271550,
      'sales_before_tax': 8665000,
      'sales_tax': 606550,
      'sales_count': 8,
      'average_invoice': 1158944,
    });
    expect(r.rowCount, 8);
    expect(r.totals['sales_total'], 9271550);
    final row = r.rows.singleWhere((e) => e['document'] == '100458');
    // ثلاثة أسطر ودفعتان لا تغيّر إجماليها.
    expect(row['sales_total'], 1444500);
    expect(row['sales_paid'], 1444500);
  });

  test('«ن»: الصافي والتكلفة التاريخية ومجمل الربح والهامش', () async {
    final summary = await f.run('sales_summary', from, to);
    final profit = await f.run('gross_profit_report', from, to);

    expect(summary.kpis['net_sales'], 8530000);
    expect(summary.kpis['net_sales_tax'], 597100);
    expect(summary.kpis['returns_total'], 144450);
    expect([for (final r in summary.rows) r['date']],
        [DateTime(2026, 12, 10), DateTime(2026, 12, 12)]);
    expect(profit.kpis, {
      'net_sales': 8530000,
      'sales_cost': 5118000,
      'gross_profit': 3412000,
      'gross_margin': 4000,
    });
    final returns = await f.run('sales_returns', from, to);
    final row = returns.rows.single;
    expect(row['returns_total'], 144450);
    expect(row['original_document'], '100458');
    expect(row['document'], startsWith('SRET-RP2-'));
    expect(returns.kpis['returns_count'], 1);
  });

  test('«ن»: الأسطر والدفعات تطابق المستندات بالفلس', () async {
    final items = await f.run('sales_by_item', from, to);
    final lines = await f.run('profit_by_item', from, to);
    final payments = await f.run('sales_by_payment', from, to);

    expect(items.totals['line_net_sales'], 8530000);
    expect(items.totals['sales_count'], 8);
    expect(items.totals['sold_quantity'], 100);
    expect(items.totals['returned_quantity'], 1);
    expect(lines.totals['sales_cost'], 5118000);
    expect(lines.totals['line_gross_profit'], 3412000);
    expect(payments.totals['payment_amount'], 9271550);
    expect(payments.totals['sales_count'], 8);
    expect({
      for (final r in payments.rows) r['payment_method.id'] ?? r['payment_method']
    }, hasLength(2));
    expect(
        {for (final r in payments.rows) r['payment_amount']},
        {444500, 9271550 - 444500});
  });

  test('«ن»: الفروع، والمجاميع الفرعية، والبحث', () async {
    final r = await f.run('sales_by_branch', from, to);

    expect({for (final row in r.rows) row['branch.id']: row['sales_total']},
        {main: 4483300, irbid: 3172550, zarqa: 1615700});
    expect(r.totals['net_sales'], 8530000);
    final detail = await f.run('sales_main', from, to,
        subtotalBy: ['branch'], search: '10045', page: 1);
    expect(
        detail.subtotals.fold<num>(0, (s, e) => s + e.totals['sales_total']!),
        9271550);
    final one = await f.run('sales_main', from, to, search: '100457');
    expect(one.rowCount, 1);
    expect(one.kpis['sales_total'], 877400);
  });

  test('نطاق الفرع يُفرض في المحرك ولو طُلبت كل الفروع', () async {
    final r = await f.run('sales_main', from, to, branches: {irbid});
    final lines = await f.run('sales_by_item', from, to, branches: {irbid});
    final paid = await f.run('sales_by_payment', from, to, branches: {irbid});
    final none = await f.run('sales_main', from, to, branches: {});

    expect(r.kpis['sales_total'], 3172550);
    expect(lines.totals['line_net_sales'], 877400 + 1225150 + 1070000 - 207550);
    expect(paid.totals['payment_amount'], 3172550);
    expect(none.rowCount, 0);
    expect(none.kpis['sales_total'], 0);
    await expectLater(
      f.run('sales_main', from, to,
          branches: {irbid}, filters: {'branch': main}),
      throwsA(isA<ReportRejected>()),
    );
  });

  test('بلا صلاحية التكلفة: لا حقل تكلفة ولا ربح في أي جزء', () async {
    bool noCost(String code) => code != PermissionCodes.productsCostView;
    final r = await f.run('sales_by_branch', from, to,
        can: noCost, subtotalBy: ['branch']);

    for (final map in [
      ...r.rows,
      r.totals,
      r.kpis,
      for (final s in r.subtotals) s.totals,
    ]) {
      expect(map.keys, isNot(contains('gross_profit')));
      expect(map.keys, isNot(contains('gross_margin')));
      expect(map.keys, isNot(contains('sales_cost')));
    }
    expect(r.totals['sales_total'], 9271550);
    await expectLater(
      f.run('sales_by_branch', from, to,
          can: noCost, sort: const [ReportSort('gross_profit')]),
      throwsA(isA<ReportRejected>()),
    );
  });

  test('المستودع والوردية ومركز التكلفة وأبناؤه والمندوب تُصفّي', () async {
    final shift = await db.into(db.shifts).insert(ShiftsCompanion.insert(
        startTime: DateTime(2026, 12, 10, 8),
        endTime: Value(DateTime(2026, 12, 10, 20)),
        userId: f.user,
        status: 'closed'));
    final parent = await db.into(db.costCenters).insert(
        CostCentersCompanion.insert(code: 'RP2-P', name: 'أب'));
    final child = await db.into(db.costCenters).insert(
        CostCentersCompanion.insert(
            code: 'RP2-C', name: 'ابن', parentId: Value(parent)));
    final rep = await db
        .into(db.employees)
        .insert(EmployeesCompanion.insert(name: 'مندوب ت2'));
    await db.customUpdate(
      'UPDATE sales_invoices SET cost_center_id = ?, rep_employee_id = ? '
      "WHERE invoice_number = '100457'",
      variables: [Variable<int>(child), Variable<int>(rep)],
      updates: {db.salesInvoices},
    );

    Future<num?> total(String filter, Object value) async => (await f.run(
            'sales_main', from, to,
            filters: {filter: value}))
        .totals['sales_total'];

    expect(await total('warehouse', irbidWh), 3172550);
    expect(await total('shift', shift), 9271550);
    expect(await total('cost_center', parent), 877400);
    expect(await total('rep', rep), 877400);
    expect(await total('user', [f.user]), 9271550);
  });

  test('كل تقرير مبيعات يُنفَّذ بكل فلتر من فلاتره', () async {
    final served = {
      'sales_documents',
      'sales_lines',
      'sales_payments',
      'material_consumption',
      'table_sessions',
    };
    final registry = ReportRegistry.standard;
    final definitions = [
      for (final d in registry.definitions)
        if (served.contains(d.datasetId)) d,
    ];
    expect(definitions, hasLength(19));

    for (final d in definitions) {
      await f.run(d.id, from, to);
      for (final id in d.filters) {
        final filter = registry.filter(id)!;
        final Object value = switch (filter.kind) {
          ReportFilterKind.entity => 999999,
          ReportFilterKind.text => 'لا شيء',
          ReportFilterKind.choice => filter.options.first.value,
          ReportFilterKind.number => 1,
        };
        final r = await f.run(d.id, from, to, filters: {id: value});
        if (filter.kind == ReportFilterKind.entity) {
          expect(r.rowCount, 0, reason: '${d.id} / $id');
        }
      }
    }
  });

  test('تكلفة الصنف الحالية واسمه لا يغيّران الربح', () async {
    await db.customUpdate(
      'UPDATE products SET cost_price = cost_price * 2 + 100, name = ? '
      'WHERE id = ?',
      variables: [const Variable<String>('اسم جديد'), Variable<int>(f.product)],
      updates: {db.products},
    );

    final r = await f.run('profit_by_item', from, to);

    expect(r.totals['line_gross_profit'], 3412000);
    expect(r.rows.single['product'], 'اسم جديد');
  });

  test('1,250 فاتورة بصفحة 50: ‏25 صفحة والمؤشر من الكل', () async {
    await db.transaction(() async {
      for (var i = 0; i < 1250; i++) {
        await f.invoice('P-$i', mainWh, DateTime(2026, 1, 5, 12), total: 2);
      }
    });
    final start = DateTime(2026, 1), end = DateTime(2026, 1, 31);

    final last = await f.run('sales_main', start, end, page: 25);
    final all = await f.run('sales_main', start, end, allRows: true);

    expect(last.pageCount, 25);
    expect(last.rows, hasLength(50));
    expect(last.rowCount, 1250);
    expect(last.kpis['sales_total'], 2500000);
    expect(last.totals['sales_total'], 2500000);
    expect(all.rows, hasLength(1250));
  });

  test('250 عميلاً لكل منهم 10.000: ‏2,500.000 والشرائح من الكل', () async {
    await db.transaction(() async {
      for (var i = 0; i < 250; i++) {
        final id = await f.customer('عميل $i');
        await f.invoice('C-$i', mainWh, DateTime(2026, 2, 5, 12),
            total: 10, customerId: id);
      }
    });
    final start = DateTime(2026, 2), end = DateTime(2026, 2, 28);

    final r = await f.run('sales_by_customer', start, end);
    final rfm = await f.run('an_customers', start, end);

    expect(r.rowCount, 250);
    expect(r.rows, hasLength(50));
    expect(r.kpis['sales_total'], 2500000);
    expect(r.rows.first['last_sale_date'], DateTime(2026, 2, 5));
    expect(rfm.rows.first['rfm_score'], isNotNull);
    expect(rfm.rows.first['customer_segment'], isNotNull);
  });

  test('الوصفة: ‏2.500 بمواد 1.000 ربحها 1.500', () async {
    final meal = await f.newProduct('RP2-MEAL');
    final raw = await f.newProduct('RP2-RAW');
    final sale = await f.invoice('B-1', irbidWh, DateTime(2026, 3, 5, 12),
        total: 2.5,
        lines: [(product: meal, qty: 1, total: 2.5, tax: 0, cost: 0)]);
    final item = await (db.select(db.salesInvoiceItems)
          ..where((i) => i.invoiceId.equals(sale)))
        .getSingle();
    final bom = await db.into(db.billOfMaterials).insert(
        BillOfMaterialsCompanion.insert(
            finishedProductId: meal, bomCode: 'RP2-BOM'));
    await db.into(db.saleBomConsumptions).insert(
          SaleBomConsumptionsCompanion.insert(
            saleInvoiceId: sale,
            saleInvoiceItemId: item.id,
            bomId: bom,
            rawMaterialId: raw,
            consumedQty: 2,
            unitCostAtSale: 0.5,
            warehouseId: irbidWh,
            globalId: 'rp2-bom-1',
          ),
        );
    final start = DateTime(2026, 3), end = DateTime(2026, 3, 31);

    final profit = await f.run('profit_by_item', start, end);
    final used = await f.run('consumption', start, end);

    expect(profit.totals['line_gross_profit'], 1500);
    expect(profit.totals['sales_cost'], 1000);
    expect(used.rows.single['material.id'], raw);
    expect(used.rows.single['consumed_quantity'], 2);
    expect(used.totals['consumed_cost'], 1000);
    expect(used.totals['sales_count'], 1);
  });

  test('كرتونتان (12) وثلاث حبات = 27 بالوحدة الأساسية', () async {
    final at = DateTime(2026, 4, 5, 12);
    await f.invoice('U-1', irbidWh, at,
        total: 24,
        lines: [(product: f.product, qty: 2, total: 24, tax: 0, cost: 0)]);
    await db.customUpdate(
      'UPDATE sales_invoice_items SET quantity_in_base = 12 WHERE invoice_id '
      "IN (SELECT id FROM sales_invoices WHERE invoice_number = 'U-1')",
      updates: {db.salesInvoiceItems},
    );
    await f.invoice('U-2', irbidWh, at,
        total: 3,
        lines: [(product: f.product, qty: 3, total: 3, tax: 0, cost: 0)]);

    final r = await f.run(
        'sales_by_item', DateTime(2026, 4), DateTime(2026, 4, 30));

    expect(r.rows.single['sold_quantity'], 27);
  });

  test('خصم 1.000 على ثلاثة أسطر متساوية: ‏0.334 و0.333 و0.333', () async {
    final Line ten = (product: f.product, qty: 1, total: 10, tax: 0, cost: 0);
    await f.invoice('D-1', irbidWh, DateTime(2026, 5, 5, 12),
        total: 29, discount: 1, lines: [ten, ten, ten]);

    final r = await f.run(
        'sales_by_item', DateTime(2026, 5), DateTime(2026, 5, 31),
        groupBy: const [],
        columns: const ['product', 'document'],
        sort: const [ReportSort('document')]);

    expect([for (final row in r.rows) row['line_discount']], [334, 333, 333]);
    expect([for (final row in r.rows) row['line_net_sales']], [9666, 9667, 9667]);
    expect(r.totals['line_net_sales'], 29000);
  });

  test('الدفع المتعدد والجزئي وفرق التقريب يساوي الإجمالي', () async {
    final at = DateTime(2026, 6, 5, 12);
    await f.invoice('M-1', irbidWh, at,
        total: 100, method: 'multiple', paid: 70, cash: 50, bank: 20);
    await f.invoice('M-2', irbidWh, at, total: 40, method: 'credit', paid: 0);
    await f.invoice('M-3', irbidWh, at, total: 10.02, paid: 10);
    await db.customUpdate(
      'UPDATE sales_invoices SET rounding_adjustment = 0.02 '
      "WHERE invoice_number = 'M-3'",
      updates: {db.salesInvoices},
    );
    final start = DateTime(2026, 6), end = DateTime(2026, 6, 30);

    final r = await f.run('sales_by_payment', start, end);
    final credit = await f.run('sales_by_payment', start, end,
        filters: {'payment_method': 'credit'});

    expect({for (final row in r.rows) row['payment_method']: row['payment_amount']},
        {'آجل': 70000, 'نقدي': 60020, 'بنك': 20000});
    expect(credit.totals['payment_amount'], 70000);
    expect(r.totals['payment_amount'], 150020);
  });

  test('تقرير الطاولات: المغلقة للإيراد، والملغاة خارجه', () async {
    final section = await db
        .into(db.tableSections)
        .insert(TableSectionsCompanion.insert(name: 'الصالة'));
    final table = await db.into(db.restaurantTables).insert(
        RestaurantTablesCompanion.insert(
            name: 'ط1', sectionId: Value(section)));
    Future<void> order(String status, int guests, int? minutes) {
      final opened = DateTime(2026, 7, 5, 12);
      return db.into(db.tableOrders).insert(TableOrdersCompanion.insert(
            tableId: table,
            status: Value(status),
            total: const Value(30),
            guestCount: Value(guests),
            openedAt: Value(opened),
            closedAt: Value(minutes == null
                ? null
                : opened.add(Duration(minutes: minutes))),
          ));
    }

    await order('closed', 2, 30);
    await order('closed', 4, 60);
    await order('open', 1, null);
    await order('cancelled', 9, 5);

    final r = await f.run(
        'tables_report', DateTime(2026, 7), DateTime(2026, 7, 31));

    expect(r.rows.single['table'], 'ط1');
    expect(r.rows.single['table_section'], 'الصالة');
    expect(r.totals, {
      'table_orders_count': 3,
      'guests': 7,
      'table_revenue': 60000,
      'table_discount': 0,
      'revenue_per_guest': 8571,
      'average_sitting': 45,
    });
  });

  test('المقارنة: مؤشرات الفترة المرجعية بالفلاتر نفسها', () async {
    await f.invoice('Y-1', irbidWh, DateTime(2025, 8, 5, 12), total: 80);
    await f.invoice('Y-2', irbidWh, DateTime(2026, 8, 5, 12), total: 100);

    final r = await f.engine.run(
      ReportRequest(
        reportId: 'sales_comparison',
        period: ReportPeriod(DateTime(2026, 8), DateTime(2026, 8, 31)),
        comparison: ReportComparison.sameLastYear,
      ),
      access: ReportAccess(can: (_) => true),
    );

    expect(r.kpis['sales_total'], 100000);
    expect(r.referenceKpis!['sales_total'], 80000);
    expect(r.rows.single['month'], DateTime(2026, 8));
  });
}
