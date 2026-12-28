import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/filters/report_filter_options.dart';
import 'package:picpos_erp/presentation/reports_center/grid/report_grid_layout.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_shell.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_slots.dart';

/// فواتير الصورة الثماني، بوحدات صغرى. الأرقام مكتوبة لا محسوبة.
final List<Map<String, Object?>> mockupInvoices = [
  _invoice(100458, 27, 'شركة النور', 'الرئيسي', 1350000, 94500, 1444500),
  _invoice(100457, 27, 'مؤسسة الخليج', 'إربد', 820000, 57400, 877400),
  _invoice(100456, 26, 'شركة المدار', 'الرئيسي', 2200000, 154000, 2354000),
  _invoice(100455, 26, 'أسواق السلام', 'الزرقاء', 530000, 37100, 567100),
  _invoice(100454, 25, 'مركز التوفير', 'الزرقاء', 980000, 68600, 1048600),
  _invoice(100453, 25, 'شركة الرائد', 'إربد', 1750000, 122500, 1872500),
  _invoice(100452, 24, 'مؤسسة الإتقان', 'الرئيسي', 640000, 44800, 684800),
  _invoice(100451, 24, 'أسواق البيان', 'إربد', 395000, 27650, 422650),
];

Map<String, Object?> _invoice(int number, int day, String customer,
        String branch, int beforeTax, int tax, int total) =>
    {
      'document': '$number',
      'document.id': number,
      'date': DateTime(2026, 12, day),
      'customer': customer,
      'branch': branch,
      'payment_method': 'نقدي',
      'sales_before_tax': beforeTax,
      'sales_tax': tax,
      'sales_total': total,
      'sales_paid': total,
      'sales_remaining': 0,
    };

const mockupTotals = <String, num?>{
  'sales_before_tax': 8665000,
  'sales_tax': 606550,
  'sales_total': 9271550,
  'sales_paid': 9271550,
  'sales_remaining': 0,
};

const mockupKpis = <String, num?>{
  'sales_total': 9271550,
  'sales_before_tax': 8665000,
  'sales_tax': 606550,
  'sales_count': 8,
  'average_invoice': 1158944,
};

ReportSubtotal _branch(String name, int count, int before, int tax, int total) =>
    ReportSubtotal(keys: {'branch': name}, rowCount: count, totals: {
      'sales_before_tax': before,
      'sales_tax': tax,
      'sales_total': total,
      'sales_paid': total,
      'sales_remaining': 0,
    });

final mockupBranches = [
  _branch('إربد', 3, 2965000, 207550, 3172550),
  _branch('الرئيسي', 3, 4190000, 293300, 4483300),
  _branch('الزرقاء', 2, 1510000, 105700, 1615700),
];

ReportResult mockupResult(
  ReportRequest request, {
  List<Map<String, Object?>>? rows,
  int? rowCount,
  Map<String, num?> kpis = mockupKpis,
  Map<String, num?>? referenceKpis,
  DateTime? localCopyAsOf,
}) {
  final shown = [...rows ?? mockupInvoices]
    ..sort((a, b) {
      for (final s in request.sort ?? const <ReportSort>[]) {
        final order =
            (a[s.id]! as Comparable).compareTo(b[s.id]! as Comparable);
        if (order != 0) return s.descending ? -order : order;
      }
      return 0;
    });
  return ReportResult(
    executionId: 'run-1',
    reportId: request.reportId,
    extractedAt: DateTime(2026, 12, 27, 10, 15),
    currencyCode: 'JOD',
    decimalPlaces: 3,
    rows: shown,
    rowCount: rowCount ?? shown.length,
    page: request.page,
    pageSize: request.pageSize,
    totals: mockupTotals,
    kpis: kpis,
    subtotals: request.subtotalBy.contains('branch') ? mockupBranches : const [],
    referenceKpis: referenceKpis,
    localCopyAsOf: localCopyAsOf,
  );
}

/// منفّذ وهمي: يسجّل الطلبات ويعيد [respond]. لا يحسب شيئاً.
class FakeReportEngine implements ReportEngine {
  FakeReportEngine([Future<ReportResult> Function(ReportRequest)? respond])
      : respond = respond ?? ((r) async => mockupResult(r));

  Future<ReportResult> Function(ReportRequest request) respond;
  final List<ReportRequest> requests = [];

  @override
  Future<ReportResult> run(ReportRequest request,
      {required ReportAccess access}) {
    requests.add(request);
    return respond(request);
  }
}

class FakeOptionSource implements ReportFilterOptionSource {
  final List<(String filterId, List<Object> parents)> calls = [];

  @override
  Future<List<ReportFilterOption>> load(
    ReportFilter filter, {
    required ReportAccess access,
    required List<Object> parentValues,
  }) async {
    calls.add((filter.id, parentValues));
    return switch (filter.id) {
      'branch' => const [
          ReportFilterOption(1, 'الرئيسي'),
          ReportFilterOption(2, 'إربد'),
          ReportFilterOption(3, 'الزرقاء'),
        ],
      'warehouse' => const [ReportFilterOption(7, 'مستودع إربد')],
      _ => const [ReportFilterOption(5, 'خيار')],
    };
  }
}

class MemoryLayoutStore implements ReportGridLayoutStore {
  final Map<String, String> saved = {};

  @override
  Future<ReportGridLayout?> load(String reportId) async =>
      ReportGridLayout.tryDecode(saved[reportId]);

  @override
  Future<void> save(String reportId, ReportGridLayout? layout) async =>
      layout == null
          ? saved.remove(reportId)
          : saved[reportId] = layout.encode();
}

ReportEnvironment reportEnvironment({bool lite = false, bool features = true}) =>
    ReportEnvironment(
      isLite: lite,
      featureEnabled: (_) => features,
      eInvoicePlatform: null,
    );

ReportsCenterController reportsController({
  ReportEngine? engine,
  ReportFilterOptionSource? options,
  ReportGridLayoutStore? layouts,
  ReportAccess? access,
  ReportEnvironment? environment,
}) =>
    ReportsCenterController(
      engine: engine ?? FakeReportEngine(),
      optionSource: options ?? FakeOptionSource(),
      layoutStore: layouts ?? MemoryLayoutStore(),
      access: access ?? ReportAccess(can: (_) => true),
      environment: environment ?? reportEnvironment(),
      clock: () => DateTime(2026, 12, 27, 10),
    );

Future<void> pumpReportsCenter(
  WidgetTester tester,
  ReportsCenterController controller, {
  ReportsCenterSlots slots = const ReportsCenterSlots(),
  Size size = const Size(1366, 768),
  bool dark = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? PicPosTheme.darkTheme : PicPosTheme.lightTheme,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(
        body: ReportsCenterShell(controller: controller, slots: slots),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}