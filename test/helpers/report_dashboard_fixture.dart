// منفّذ وهمي للوحة الإدارة ومخزن مشاركة وهمي، لاختبارات الواجهة ولقطاتها.
import 'package:picpos_erp/domain/reporting/report_share.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

import 'reports_center_fixture.dart';

/// أرقام الصورة موزّعة على تقارير اللوحة. خسارة 100.000 صارت 50.000.
Future<ReportResult> dashboardResult(ReportRequest r) async {
  ReportResult result(
    Map<String, num?> kpis, {
    List<Map<String, Object?>> rows = const [],
    Map<String, num?>? reference,
  }) =>
      ReportResult(
        executionId: 'run',
        reportId: r.reportId,
        extractedAt: DateTime(2026, 12, 27, 10, 15),
        currencyCode: 'JOD',
        decimalPlaces: 3,
        rows: rows,
        rowCount: rows.length,
        page: 1,
        pageSize: r.pageSize,
        totals: kpis,
        kpis: kpis,
        referenceKpis: r.comparison == null ? null : reference,
      );

  // الأشهر الأقدم أصغر، كي يُرى اتجاه.
  final scale = r.period == null ? 12 : r.period!.from.month;
  int of(int value) => value * scale ~/ 12;
  return switch (r.reportId) {
    'income_statement' => result({
        'ledger_net_sales': of(8530000),
        'ledger_gross_profit': of(3412000),
        'operating_expenses': of(3462000),
        'net_profit': -of(50000),
      }, reference: {
        'ledger_net_sales': 8000000,
        'ledger_gross_profit': 3000000,
        'operating_expenses': 3100000,
        'net_profit': -100000,
      }),
    'sales_summary' => result({'net_sales': of(8530000)}),
    'gross_profit_report' => result({'gross_profit': of(3412000)}),
    'customer_balances' =>
      result({'receivable_balance': 12450750, 'advance_balance': 350000}),
    'supplier_balances' =>
      result({'payable_balance': 7310200, 'advance_balance': 0}),
    'stock_valuation' => result({'stock_value': 45210500}),
    'inv_gl_reconciliation' => result({'ledger_amount': 45208000}),
    'liquidity_report' => result({'liquidity': 18904350}),
    'sales_by_branch' => result({
        'net_sales': 8530000,
      }, rows: [
        {'branch': 'الرئيسي', 'branch.id': 1, 'net_sales': 4055000},
        {'branch': 'إربد', 'branch.id': 2, 'net_sales': 2965000},
        {'branch': 'الزرقاء', 'branch.id': 3, 'net_sales': 1110000},
        {'branch': null, 'net_sales': 400000},
      ]),
    'low_stock' => result({}, rows: [
        for (final (name, short) in const [
          ('ورق طباعة A4', 120),
          ('حبر طابعة أسود', 44),
          ('شريط لاصق شفاف', 30),
          ('دفتر 100 ورقة', 18),
          ('قلم أزرق', 12),
          ('ملف بلاستيك', 4),
        ])
          {'product': name, 'shortage_quantity': short},
      ]),
    'cust_aging' => result({
        'age_31_60': 900000,
        'age_61_90': 350000,
        'age_over_90': 125500,
      }, rows: [
        {'party': 'شركة المدار', 'age_31_60': 900000},
        {'party': 'مؤسسة الخليج', 'age_61_90': 350000},
        {'party': 'أسواق البيان', 'age_over_90': 125500},
        {'party': 'شركة النور', 'age_0_30': 500000},
      ]),
    _ => mockupResult(r),
  };
}

/// مشاركة في الذاكرة: من [deferred] يتعذر أول مرة.
class MemoryShareStore implements ReportShareStore {
  MemoryShareStore({this.ready = true});

  bool ready;
  final Set<String> deferred = {};
  final List<ReportShare> sent = [];
  final List<String> whatsapp = [];

  @override
  Future<bool> emailReady() async => ready;

  @override
  Future<ReportShareOutcome> email(ReportShare share) async {
    sent.add(share);
    return ReportShareOutcome([
      for (final address in share.recipients)
        ReportDelivery(
            address,
            deferred.remove(address)
                ? ReportDeliveryStatus.deferred
                : ReportDeliveryStatus.sent),
    ]);
  }

  @override
  Future<void> recordWhatsapp(ReportRequest request, String phone) async =>
      whatsapp.add(phone);
}
