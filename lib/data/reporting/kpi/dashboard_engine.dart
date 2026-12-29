import '../../../core/logging/app_logger.dart';
import '../../../domain/reporting/reporting.dart';
import 'dashboard_model.dart';

/// ينفّذ طلباً بصلاحيات مستخدم اللوحة: محرك الرئيسي أو طلبه عبر الشبكة.
typedef DashboardRun = Future<ReportResult> Function(ReportRequest request);

/// نتيجة تقرير واحد للوحة، أو سبب غيابها.
typedef _Run = ({DashboardStatus status, ReportResult? result});

const _denied = (status: DashboardStatus.denied, result: null);

/// لوحة الإدارة من تقارير المركز نفسها: كل رقم إجمالي تقرير يمكن فتحه، فيطابقه
/// بالفلس.
///
/// اللوحة من الأستاذ حيث للمؤشر أستاذ، ومعه قيمة المستندات لسطر المطابقة. ومن
/// لا يفتح قائمة الدخل يرى صافي المبيعات من المستندات.
class DashboardEngine {
  DashboardEngine({
    required this.run,
    required this.environment,
    ReportRegistry? registry,
  }) : registry = registry ?? ReportRegistry.standard;

  final DashboardRun run;
  final ReportEnvironment environment;
  final ReportRegistry registry;

  static const int trendPoints = 6;
  static const int alertRows = 5;

  static const String income = 'income_statement';
  static const String salesSummary = 'sales_summary';
  static const String grossProfit = 'gross_profit_report';
  static const String byBranch = 'sales_by_branch';
  static const String lowStock = 'low_stock';
  static const String customerAging = 'cust_aging';

  static const List<String> overdueBuckets = [
    'age_31_60', 'age_61_90', 'age_over_90', //
  ];

  /// فترات الاتجاه: أشهر تقويمية حين تبدأ الفترة أول شهرها ولا تتجاوزه، وإلا
  /// فترات ملاصقة بطولها. والأخيرة هي الفترة المختارة نفسها.
  static List<ReportPeriod> trendPeriods(ReportPeriod period) {
    final from = period.from, to = period.to;
    if (from.day == 1 && from.month == to.month && from.year == to.year) {
      return [
        for (var i = trendPoints - 1; i > 0; i--)
          ReportPeriod(DateTime(from.year, from.month - i),
              DateTime(from.year, from.month - i + 1, 0)),
        period,
      ];
    }
    final periods = [period];
    while (periods.length < trendPoints) {
      periods.insert(0, periods.first.previous);
    }
    return periods;
  }

  /// الطلب الذي تقرأ منه اللوحة، وهو نفسه الذي يُفتح به التقرير من بطاقته.
  ReportRequest requestFor(
    ReportDefinition report,
    ReportPeriod period,
    int? branchId, {
    bool compare = false,
    bool allRows = false,
  }) {
    final initial = ReportRequest.initial(report, period.to);
    final timed = report.timing == ReportTiming.period;
    return ReportRequest(
      reportId: report.id,
      period: timed ? period : null,
      asOf: report.timing == ReportTiming.asOf ? period.to : null,
      filters: {
        ...initial.filters,
        if (branchId != null && report.filters.contains(kBranchFilterId))
          kBranchFilterId: [branchId],
      },
      comparison: compare && timed ? ReportComparison.previousPeriod : null,
      pageSize: 1,
      allRows: allRows,
    );
  }

  /// `null` = التقرير غير موجود في هذا الإصدار.
  Future<_Run?> _run(
    String id,
    ReportPeriod period,
    int? branchId, {
    bool compare = false,
    bool allRows = false,
  }) async {
    final report = registry.report(id)!;
    if (!environment.allows(report)) return null;
    // لا تُقارَن أرقام الشركة بأرقام فرع.
    if (branchId != null && !report.filters.contains(kBranchFilterId)) {
      return null;
    }
    try {
      return (
        status: DashboardStatus.ready,
        result: await run(requestFor(report, period, branchId,
            compare: compare, allRows: allRows)),
      );
    } on ReportRejected catch (rejected) {
      if (rejected.issues.any((i) =>
          i.code == ReportIssueCode.permissionDenied ||
          i.code == ReportIssueCode.branchOutOfScope)) {
        return _denied;
      }
      AppLogger.instance.error('رُفض تقرير لوحة الإدارة $id', rejected);
      return (status: DashboardStatus.failed, result: null);
    } catch (error, stack) {
      AppLogger.instance.error('فشل تقرير لوحة الإدارة $id', error, stack);
      return (status: DashboardStatus.failed, result: null);
    }
  }

  static num? _value(_Run? run, String measure) =>
      run?.result?.kpis[measure] ?? run?.result?.totals[measure];

  Future<DashboardData> load(ReportPeriod period, {int? branchId}) async {
    Future<_Run?> read(String id, {bool compare = false, bool allRows = false}) =>
        _run(id, period, branchId, compare: compare, allRows: allRows);

    final statement = read(income, compare: true);
    final sales = read(salesSummary, compare: true);
    final profit = read(grossProfit, compare: true);
    final receivables = read('customer_balances');
    final payables = read('supplier_balances');
    final stock = read('stock_valuation');
    final stockLedger = read('inv_gl_reconciliation');
    final liquidity = read('liquidity_report');
    final branches = read(byBranch, allRows: true);
    final reorder = read(lowStock, allRows: true);
    final aging = read(customerAging, allRows: true);

    final ledger = await statement, documents = await sales;
    final gross = await profit, shares = await branches;
    final useLedger = ledger?.status == DashboardStatus.ready;

    DashboardCard card(
      DashboardMetric metric,
      String reportId,
      String measure,
      _Run source, {
      bool fromLedger = false,
      num? documentValue,
      num? ledgerValue,
      String? advance,
    }) {
      final value = _value(source, measure);
      return DashboardCard(
        metric: metric,
        reportId: reportId,
        measureId: measure,
        // مقياس حجبه المحرك (تكلفة) لا قيمة له ولا يُعرض صفراً.
        status: source.status == DashboardStatus.ready && value == null
            ? DashboardStatus.denied
            : source.status,
        value: value,
        previous: source.result?.referenceKpis?[measure],
        fromLedger: fromLedger,
        documentValue: documentValue,
        ledgerValue: ledgerValue,
        advance: advance == null ? null : _value(source, advance),
      );
    }

    final cards = <DashboardCard>[];
    if (useLedger) {
      cards.add(card(DashboardMetric.netSales, income, 'ledger_net_sales',
          ledger!,
          fromLedger: true,
          documentValue: _value(documents, 'net_sales'),
          ledgerValue: _value(ledger, 'ledger_net_sales')));
      cards.add(card(DashboardMetric.grossProfit, income,
          'ledger_gross_profit', ledger,
          fromLedger: true,
          documentValue: _value(gross, 'gross_profit'),
          ledgerValue: _value(ledger, 'ledger_gross_profit')));
    } else {
      if (documents != null) {
        cards.add(card(
            DashboardMetric.netSales, salesSummary, 'net_sales', documents));
      }
      if (gross != null) {
        cards.add(card(
            DashboardMetric.grossProfit, grossProfit, 'gross_profit', gross));
      }
    }
    if (ledger != null) {
      cards
        ..add(card(DashboardMetric.operatingExpenses, income,
            'operating_expenses', ledger,
            fromLedger: true))
        ..add(card(DashboardMetric.netProfit, income, 'net_profit', ledger,
            fromLedger: true));
    }
    final ar = await receivables, ap = await payables;
    if (ar != null) {
      cards.add(card(DashboardMetric.receivables, 'customer_balances',
          'receivable_balance', ar,
          fromLedger: true, advance: 'advance_balance'));
    }
    if (ap != null) {
      cards.add(card(DashboardMetric.payables, 'supplier_balances',
          'payable_balance', ap,
          fromLedger: true, advance: 'advance_balance'));
    }
    final value = await stock, inLedger = await stockLedger;
    if (value != null) {
      cards.add(card(DashboardMetric.inventoryValue, 'stock_valuation',
          'stock_value', value,
          documentValue: _value(value, 'stock_value'),
          ledgerValue: _value(inLedger, 'ledger_amount')));
    }
    final cash = await liquidity;
    if (cash != null) {
      cards.add(card(
          DashboardMetric.liquidity, 'liquidity_report', 'liquidity', cash));
    }

    // آخر نقطة هي نتيجة البطاقة نفسها، فلا تختلفان.
    final periods = trendPeriods(period);
    final current = useLedger ? ledger : documents;
    final earlier = current?.status != DashboardStatus.ready
        ? const <_Run?>[]
        : await Future.wait([
            for (final p in periods.take(periods.length - 1))
              _run(useLedger ? income : salesSummary, p, branchId),
          ]);
    DashboardTrendPoint point(ReportPeriod p, _Run? r, _Run? profitRun) =>
        DashboardTrendPoint(
          p,
          netSales: _value(r, useLedger ? 'ledger_net_sales' : 'net_sales'),
          grossProfit: useLedger
              ? _value(r, 'ledger_gross_profit')
              : _value(profitRun, 'gross_profit'),
        );
    final trend = <DashboardTrendPoint>[
      if (current?.status == DashboardStatus.ready) ...[
        for (final (i, r) in earlier.indexed)
          point(
              periods[i],
              r,
              useLedger || gross?.status != DashboardStatus.ready
                  ? null
                  : await _run(grossProfit, periods[i], branchId)),
        point(period, current, gross),
      ],
    ];

    final shareResult = shares?.result;
    final any = [documents, ledger, value, cash, ar]
        .map((r) => r?.result)
        .nonNulls
        .firstOrNull;
    return DashboardData(
      period: period,
      branchId: branchId,
      currencyCode: any?.currencyCode ?? shareResult?.currencyCode ?? '',
      decimalPlaces:
          any?.decimalPlaces ?? shareResult?.decimalPlaces ?? 3,
      extractedAt: any?.extractedAt ?? DateTime.now(),
      cards: cards,
      trend: trend,
      trendFromLedger: useLedger,
      branches: [
        for (final row in shareResult?.rows ?? const <Map<String, Object?>>[])
          DashboardBranchShare(
            row['$kBranchFilterId.id'] as int?,
            row[kBranchFilterId] as String?,
            row['net_sales'] as num? ?? 0,
          ),
      ]..sort((a, b) => b.netSales.compareTo(a.netSales)),
      branchesTotal: _value(shares, 'net_sales'),
      branchesStatus: shares?.status ?? DashboardStatus.denied,
      reorder: _reorder(await reorder),
      overdue: _overdue(await aging),
    );
  }

  static DashboardAlert? _reorder(_Run? run) {
    if (run == null) return null;
    final result = run.result;
    if (result == null) {
      return DashboardAlert(reportId: lowStock, status: run.status);
    }
    final rows = [
      for (final r in result.rows)
        DashboardAlertRow(
            '${r['product']}', r['shortage_quantity'] as num? ?? 0),
    ]..sort((a, b) => b.value.compareTo(a.value));
    return DashboardAlert(
      reportId: lowStock,
      status: run.status,
      count: result.rowCount,
      rows: rows.take(alertRows).toList(),
    );
  }

  /// ما تأخر أكثر من 30 يوماً عن استحقاقه، من تقرير أعمار العملاء.
  static DashboardAlert? _overdue(_Run? run) {
    if (run == null) return null;
    final result = run.result;
    if (result == null) {
      return DashboardAlert(reportId: customerAging, status: run.status);
    }
    num late(Map<String, num?> values) => overdueBuckets.fold<num>(
        0, (sum, bucket) => sum + (values[bucket] ?? 0));
    final rows = [
      for (final r in result.rows)
        DashboardAlertRow('${r['party']}', late({
          for (final b in overdueBuckets) b: r[b] as num?,
        })),
    ]..removeWhere((r) => r.value <= 0);
    rows.sort((a, b) => b.value.compareTo(a.value));
    return DashboardAlert(
      reportId: customerAging,
      status: run.status,
      count: rows.length,
      total: late(result.totals),
      rows: rows.take(alertRows).toList(),
    );
  }
}
