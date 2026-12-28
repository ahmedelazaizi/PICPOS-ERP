// ت1: ما يُرفض من الطلب قبل أن يصل إلى أي استعلام، وشكلُ النتيجة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';

final _now = DateTime(2026, 12, 27, 12);
final _december = ReportPeriod(DateTime(2026, 12, 1), DateTime(2026, 12, 27));
final _full = ReportAccess(can: (_) => true);
final _environment = ReportEnvironment(
  isLite: false,
  featureEnabled: (_) => true,
  eInvoicePlatform: 'jofotara',
);

List<ReportIssueCode> _codes(
  ReportRequest request, {
  ReportAccess? access,
  ReportEnvironment? environment,
}) =>
    [
      for (final i in ReportRegistry.standard.check(
        request,
        access: access ?? _full,
        environment: environment ?? _environment,
      ))
        i.code,
    ];

ReportRequest _sales({
  Map<String, Object> filters = const {},
  List<String>? measures,
  List<String>? columns,
  List<String>? groupBy,
  List<ReportSort>? sort,
  int page = 1,
  int pageSize = 50,
}) =>
    ReportRequest(
      reportId: 'sales_main',
      period: _december,
      filters: filters,
      measures: measures,
      columns: columns,
      groupBy: groupBy,
      sort: sort,
      page: page,
      pageSize: pageSize,
    );

ReportAccess _having(Set<String> codes, {Set<int>? branches}) =>
    ReportAccess(can: codes.contains, allowedBranchIds: branches);

void main() {
  final registry = ReportRegistry.standard;

  test('الطلبُ الافتراضي لكل تقريرٍ مقبولٌ متى اكتملت فلاتره الإلزامية', () {
    for (final d in registry.definitions) {
      final issues = registry.check(
        ReportRequest.initial(d, _now),
        access: _full,
        environment: _environment,
      );
      final expected = [
        for (final id in d.requiredFilters)
          if (!d.defaults.containsKey(id)) id,
      ];
      expect([for (final i in issues) i.subject], expected, reason: d.id);
      expect(issues.every((i) => i.code == ReportIssueCode.missingFilter),
          isTrue,
          reason: d.id);
    }
  });

  test('مقياسُ رأسٍ يُطلب على تقرير أسطرٍ مرفوض', () {
    final request = ReportRequest(
      reportId: 'sales_by_item',
      period: _december,
      measures: const ['sold_quantity', 'sales_total'],
    );
    final issues = registry.check(request,
        access: _full, environment: _environment);
    expect(issues.single.code, ReportIssueCode.grainMismatch);
    expect(issues.single.subject, 'sales_total');
    expect(
        () => registry.ensureValid(request,
            access: _full, environment: _environment),
        throwsA(isA<ReportRejected>()));
  });

  test('الفترةُ إلزامية لتقارير الفترة، ومرفوضةٌ حيث لا تُقرأ', () {
    expect(_codes(const ReportRequest(reportId: 'sales_main')),
        [ReportIssueCode.missingPeriod]);
    expect(
        _codes(ReportRequest(reportId: 'cust_aging', period: _december)),
        [ReportIssueCode.missingDate, ReportIssueCode.periodNotSupported]);
    expect(
        _codes(ReportRequest(reportId: 'cust_aging', asOf: _now)), isEmpty);
    expect(_codes(const ReportRequest(reportId: 'low_stock')), isEmpty);
  });

  test('تقريرٌ أو حقلٌ أو فلترٌ أو مقياسٌ مجهول مرفوض', () {
    expect(_codes(const ReportRequest(reportId: 'nope')),
        [ReportIssueCode.unknownReport]);
    expect(_codes(_sales(columns: ['document', 'salary'])),
        [ReportIssueCode.unknownField]);
    expect(_codes(_sales(groupBy: ['product'])),
        [ReportIssueCode.unknownField]);
    expect(_codes(_sales(measures: ['sales_total', 'nope'])),
        [ReportIssueCode.unknownMeasure]);
    expect(_codes(_sales(filters: {'product': 1})),
        [ReportIssueCode.unknownFilter]);
    expect(_codes(_sales(sort: [const ReportSort('nope')])),
        [ReportIssueCode.invalidSort]);
  });

  test('قيمةُ الفلتر تُفحص بنوعها وخياراتها', () {
    expect(_codes(_sales(filters: {'payment_method': 'cash'})), isEmpty);
    expect(
        _codes(_sales(filters: {
          'payment_method': ['cash', 'click'],
          'branch': [1, 2],
          'customer': 7,
        })),
        isEmpty);
    for (final bad in <Map<String, Object>>[
      {'payment_method': 'gold'},
      {'payment_method': <String>[]},
      {'branch': "1' OR 1=1"},
      {'customer': 1.5},
      {'branch': [1, 'x']},
    ]) {
      expect(_codes(_sales(filters: bad)), [ReportIssueCode.invalidFilterValue],
          reason: '$bad');
    }
  });

  test('الفلترُ الإلزامي والفلترُ المقفل', () {
    expect(_codes(ReportRequest(reportId: 'cust_statement', period: _december)),
        [ReportIssueCode.missingFilter]);
    expect(
        _codes(ReportRequest(
            reportId: 'cust_statement',
            period: _december,
            filters: const {'customer': 4})),
        isEmpty);
    // نوعُ المستند مقفلٌ على «فاتورة» في المبيعات التفصيلية.
    expect(_codes(_sales(filters: {'document_kind': 'return'})),
        [ReportIssueCode.lockedFilter]);
    expect(
        registry.report('sales_main')!.filtersFor(_sales(filters: {'user': 3})),
        {'user': 3, 'document_kind': 'invoice'});
  });

  test('الصفحة: من 1، وحجمها بين 1 و500', () {
    expect(_codes(_sales(page: 0)), [ReportIssueCode.invalidPage]);
    expect(_codes(_sales(pageSize: 0)), [ReportIssueCode.invalidPage]);
    expect(_codes(_sales(pageSize: 501)), [ReportIssueCode.invalidPage]);
    expect(_codes(_sales(pageSize: 500)), isEmpty);
  });

  test('المقارنةُ لتقارير الفترة وحدها', () {
    expect(
        _codes(ReportRequest(
            reportId: 'cust_aging',
            asOf: _now,
            comparison: ReportComparison.previousPeriod)),
        [ReportIssueCode.comparisonNotSupported]);
    expect(
        _codes(ReportRequest(
            reportId: 'sales_main',
            period: _december,
            comparison: ReportComparison.sameLastYear)),
        isEmpty);
  });

  group('الصلاحيات', () {
    test('بلا reports_view أو بلا رمز التقرير ← مرفوض بلا تفاصيل أخرى', () {
      expect(
          _codes(_sales(measures: ['nope']),
              access: _having({PermissionCodes.reportsSales})),
          [ReportIssueCode.permissionDenied]);
      expect(_codes(_sales(), access: _having({PermissionCodes.reportsView})),
          [ReportIssueCode.permissionDenied]);
      expect(
          _codes(_sales(),
              access: _having({
                PermissionCodes.reportsView,
                PermissionCodes.reportsSales,
              })),
          isEmpty);
    });

    test('مقياسُ الربح: يُرفض إن طُلب، ويُحذف من الافتراضي بلا رمز التكلفة', () {
      final access = _having({
        PermissionCodes.reportsView,
        PermissionCodes.reportsSales,
        PermissionCodes.reportsProfit,
      });
      final d = registry.report('sales_by_branch')!;
      expect(d.measures, contains('gross_profit'));
      expect(
          _codes(
              ReportRequest(
                  reportId: d.id,
                  period: _december,
                  measures: const ['gross_profit']),
              access: access),
          [ReportIssueCode.permissionDenied]);
      expect(_codes(ReportRequest(reportId: d.id, period: _december),
          access: access), isEmpty);
      final visible = registry.visibleMeasures(d, access);
      expect(visible, contains('net_sales'));
      expect(visible, isNot(contains('gross_profit')));
      expect(registry.visibleMeasures(d, _full), d.measures);
    });

    test('فرعٌ خارج النطاق مرفوض، وكلُّ الفروع مقبولٌ ليقصّه المحرك', () {
      final irbid = _having({
        PermissionCodes.reportsView,
        PermissionCodes.reportsSales,
      }, branches: {2});
      expect(_codes(_sales(filters: {'branch': 1}), access: irbid),
          [ReportIssueCode.branchOutOfScope]);
      expect(_codes(_sales(filters: {'branch': [1, 2]}), access: irbid),
          [ReportIssueCode.branchOutOfScope]);
      expect(_codes(_sales(filters: {'branch': 2}), access: irbid), isEmpty);
      expect(_codes(_sales(), access: irbid), isEmpty);
    });

    test('المؤشراتُ والفرزُ الافتراضي لا يكشفان الربح بلا رمز التكلفة', () {
      final access = _having({
        PermissionCodes.reportsView,
        PermissionCodes.reportsProfit,
      });
      final d = registry.report('profit_by_item')!;
      expect(d.kpis, contains('line_gross_profit'));
      expect(registry.visibleKpis(d, access),
          isNot(contains('line_gross_profit')));
      expect([for (final s in registry.defaultSort(d, access)) s.id],
          isNot(contains('line_gross_profit')));
      expect(registry.defaultSort(d, _full), d.sort);
    });

    test('قائمةُ المتاح لا تكشف محجوباً: صلاحيةً أو إصداراً', () {
      final sales = _having({
        PermissionCodes.reportsView,
        PermissionCodes.reportsSales,
      });
      final ids = [
        for (final d in registry.available(sales, _environment)) d.id,
      ];
      expect(ids, contains('sales_main'));
      expect(ids, isNot(contains('purch_main')));
      expect(ids, isNot(contains('payroll_report')));
      final lite = ReportEnvironment(
        isLite: true,
        featureEnabled: (_) => true,
        eInvoicePlatform: 'jofotara',
      );
      expect([for (final d in registry.available(_full, lite)) d.id],
          isNot(contains('trial_balance')));
      expect(
          _codes(ReportRequest(reportId: 'trial_balance', period: _december),
              environment: lite),
          [ReportIssueCode.unavailableReport]);
    });
  });

  group('النتيجة', () {
    ReportResult result({int rowCount = 1250, int pageSize = 50}) =>
        ReportResult(
          executionId: 'run-1',
          reportId: 'sales_main',
          extractedAt: _now,
          currencyCode: 'JOD',
          decimalPlaces: 3,
          rows: const [
            {'document': '100458', 'sales_total': 1444500},
          ],
          rowCount: rowCount,
          page: 1,
          pageSize: pageSize,
          totals: const {'sales_total': 9271550},
          kpis: const {'sales_total': 9271550, 'sales_count': 8},
        );

    test('1,250 صفاً بصفحة 50 ← 25 صفحة، والمجموعُ من الكل لا من الصفحة', () {
      expect(result().pageCount, 25);
      expect(result(rowCount: 1251).pageCount, 26);
      expect(result().totals['sales_total'], 9271550);
      expect(result().isLocalCopy, isFalse);
    });

    test('عددٌ أقلُّ من الصفوف المعروضة ← مرفوض، وبلا نتائج صفحةٌ واحدة', () {
      expect(() => result(rowCount: 0), throwsArgumentError);
      expect(
          ReportResult(
            executionId: 'run-2',
            reportId: 'sales_main',
            extractedAt: _now,
            currencyCode: 'JOD',
            decimalPlaces: 3,
            rows: const [],
            rowCount: 0,
            page: 1,
            pageSize: 50,
            totals: const {},
            kpis: const {},
          ).pageCount,
          1);
    });
  });

  test('المجموعُ الفرعي بعمودٍ معروضٍ فقط، ولا يكون بمقياس', () {
    List<ReportIssueCode> by(String id) => _codes(ReportRequest(
        reportId: 'sales_main', period: _december, subtotalBy: [id]));
    expect(by('branch'), isEmpty);
    expect(by('courier'), [ReportIssueCode.unknownField]);
    expect(by('sales_total'), [ReportIssueCode.unknownField]);
  });
}
