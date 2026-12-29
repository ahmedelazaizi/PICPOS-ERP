// «ت13» — لوحة الإدارة على المحرّكين: كل رقم هو رقم تقريره.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/reporting/all_report_sources.dart';
import 'package:picpos_erp/data/reporting/engine/local_report_engine.dart';
import 'package:picpos_erp/data/reporting/kpi/dashboard_engine.dart';
import 'package:picpos_erp/data/reporting/kpi/dashboard_model.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import 'reporting_sales_fixture.dart';

void reportDashboardCases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late ReportingFixture f;
  late int mainBranch, irbid;

  final now = DateTime.now();
  final month = ReportPeriod(DateTime(now.year, now.month), now);
  final environment = ReportEnvironment(
    isLite: false,
    featureEnabled: (_) => true,
    eInvoicePlatform: null,
  );

  DashboardEngine dashboard({Set<String> without = const {}}) {
    final engine = LocalReportEngine(db,
        environment: environment, sources: allReportSources(db));
    final access = ReportAccess(can: (code) => !without.contains(code));
    return DashboardEngine(
      run: (request) => engine.run(request, access: access),
      environment: environment,
    );
  }

  setUpAll(() async {
    DiagnosticLogger.enableTestMode();
    db = await boot();
    f = ReportingFixture(db);
    await f.seed();
    final first = (await db.getDefaultWarehouse())!;
    mainBranch = first.branchId ?? await f.branch('الرئيسي');
    if (first.branchId == null) {
      await (db.update(db.warehouses)..where((w) => w.id.equals(first.id)))
          .write(WarehousesCompanion(branchId: Value(mainBranch)));
    }
    irbid = await f.branch('إربد');
    final second = await f.warehouse('مستودع إربد', irbid);
    final loose = await f.warehouse('مستودع بلا فرع', null);
    final customer = await f.customer('عميل متأخر');
    final product = await db.insertProduct(ProductsCompanion.insert(
        code: 'D-1',
        name: 'صنف ناقص',
        costPrice: const Value(0.4),
        minStock: const Value(500),
        trackInventory: const Value(true)));
    for (final w in [first.id, second, loose]) {
      await db.adjustStock(
          productId: product, warehouseId: w, quantity: 100, type: 'in');
    }
    var seq = 0;
    for (final (warehouse, quantity) in [
      (first.id, 10.0),
      (second, 4.0),
      (loose, 3.0),
    ]) {
      await db.createSalesInvoice(
        invoiceNumber: 'D-${seq++}',
        warehouseId: warehouse,
        userId: f.user,
        customerId: customer,
        subtotal: quantity * 1.25,
        discount: 0,
        tax: 0,
        total: quantity * 1.25,
        paid: 0,
        paymentMethod: 'credit',
        items: [
          SalesInvoiceItemsCompanion.insert(
            invoiceId: 0,
            productId: product,
            quantity: quantity,
            unitPrice: 1.25,
            total: quantity * 1.25,
          ),
        ],
      );
    }
  });

  tearDownAll(() => dispose());

  DashboardCard card(DashboardData data, DashboardMetric metric) =>
      data.cards.singleWhere((c) => c.metric == metric);

  Future<void> expectCardsMatchReports(
      DashboardEngine engine, DashboardData data) async {
    for (final c in data.cards) {
      if (c.status != DashboardStatus.ready) continue;
      final report = engine.registry.report(c.reportId)!;
      final result = await engine
          .run(engine.requestFor(report, data.period, data.branchId));
      expect(c.value, result.kpis[c.measureId] ?? result.totals[c.measureId],
          reason: c.metric.name);
    }
  }

  test('المؤشرات الثمانية = تقاريرها، والمطابقة ظاهرة', () async {
    final engine = dashboard();
    final data = await engine.load(month);

    expect(data.cards.map((c) => c.metric), DashboardMetric.values);
    expect(data.cards.map((c) => c.status).toSet(), {DashboardStatus.ready});
    await expectCardsMatchReports(engine, data);
    // 17 وحدة × 1.250 بلا ضريبة.
    final sales = card(data, DashboardMetric.netSales);
    expect(sales.value, 21250);
    expect(sales.fromLedger, isTrue);
    expect(sales.documentValue, 21250);
    expect(sales.previous, 0);
    final profit = card(data, DashboardMetric.grossProfit);
    expect(profit.value, 21250 - 6800);
    expect(profit.documentValue, profit.value);
    expect(card(data, DashboardMetric.receivables).value, 21250);
    final stock = card(data, DashboardMetric.inventoryValue);
    expect(stock.value, 283 * 400);
    expect(stock.ledgerValue, isNotNull);
  });

  test('آخر نقطة في الاتجاه = البطاقة، وما قبلها أشهر كاملة', () async {
    final data = await dashboard().load(month);

    expect(data.trend, hasLength(DashboardEngine.trendPoints));
    expect(data.trend.last.period, month);
    expect(data.trend.last.netSales,
        card(data, DashboardMetric.netSales).value);
    expect(data.trend.last.grossProfit,
        card(data, DashboardMetric.grossProfit).value);
    final before = data.trend[data.trend.length - 2].period;
    expect(before.from, DateTime(now.year, now.month - 1));
    expect(before.to, DateTime(now.year, now.month, 0));
    expect(data.trend.first.netSales, 0);
  });

  test('مجموع الفروع و«بلا فرع» = الشركة', () async {
    final data = await dashboard().load(month);

    expect(data.branches.map((b) => b.branchId),
        containsAll(<int?>[mainBranch, irbid, null]));
    expect(data.branches.fold<num>(0, (s, b) => s + b.netSales),
        data.branchesTotal);
    expect(data.branchesTotal, 21250);
  });

  test('فرع مختار: البطاقة وتقريرها بالفرع نفسه', () async {
    final engine = dashboard();
    final data = await engine.load(month, branchId: irbid);

    expect(data.branchesTotal, 5000);
    expect(card(data, DashboardMetric.netSales).documentValue, 5000);
    await expectCardsMatchReports(engine, data);
    final request = engine.requestFor(
        engine.registry.report('income_statement')!, month, irbid);
    expect(request.filters['branch'], [irbid]);
    expect(request.period, month);
  });

  test('تنبيها إعادة الطلب والذمم من تقريريهما', () async {
    final data = await dashboard().load(month);

    expect(data.reorder!.count, 1);
    expect(data.reorder!.rows.single.value, 500 - 283);
    // فواتير اليوم لم يمض عليها 30 يوماً.
    expect(data.overdue!.count, 0);
    expect(data.overdue!.total, 0);
  });

  test('بلا صلاحية: لا صفر ولا رقم', () async {
    final data = await dashboard(without: {
      PermissionCodes.reportsProfit,
      PermissionCodes.productsCostView,
    }).load(month);

    final sales = card(data, DashboardMetric.netSales);
    expect(sales.fromLedger, isFalse);
    expect(sales.reportId, 'sales_summary');
    expect(sales.value, 21250);
    for (final metric in const [
      DashboardMetric.grossProfit,
      DashboardMetric.operatingExpenses,
      DashboardMetric.netProfit,
      DashboardMetric.inventoryValue,
    ]) {
      expect(card(data, metric).status, DashboardStatus.denied,
          reason: metric.name);
      expect(card(data, metric).value, isNull);
    }
    expect(data.trendFromLedger, isFalse);
    expect(data.trend.last.netSales, 21250);
  });

  test('فشل تقرير يُعرض فشلاً في بطاقته وحدها', () async {
    final base = dashboard();
    final data = await DashboardEngine(
      run: (request) => request.reportId == 'liquidity_report'
          ? Future.error(StateError('offline'))
          : base.run(request),
      environment: environment,
    ).load(month);

    expect(card(data, DashboardMetric.liquidity).status,
        DashboardStatus.failed);
    expect(card(data, DashboardMetric.netSales).status, DashboardStatus.ready);
  });
}
