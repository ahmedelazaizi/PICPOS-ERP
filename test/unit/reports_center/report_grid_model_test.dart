import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/filters/report_filter_draft.dart';
import 'package:picpos_erp/presentation/reports_center/grid/report_grid_columns.dart';
import 'package:picpos_erp/presentation/reports_center/grid/report_grid_layout.dart';
import 'package:picpos_erp/presentation/reports_center/grid/report_grid_model.dart';
import 'package:picpos_erp/presentation/reports_center/grid/report_value_format.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/reports_center_fixture.dart';

void main() {
  final registry = ReportRegistry.standard;
  final everything = ReportAccess(can: (_) => true);

  group('تنسيق القيم', () {
    const jod = ReportValueFormat(decimalPlaces: 3);

    test('المبلغ وحدات صغرى بمنازل النتيجة', () {
      expect(jod.money(9271550), '9,271.550');
      expect(jod.money(5), '0.005');
      expect(jod.money(-35000), '-35.000');
      expect(jod.money(0), '0.000');
      expect(const ReportValueFormat(decimalPlaces: 2).money(123456), '1,234.56');
      expect(const ReportValueFormat(decimalPlaces: 0).money(1234), '1,234');
    });

    test('بقية الأنواع', () {
      String of(String id, num? v) => jod.measure(registry.measure(id)!, v);
      expect(of('gross_margin', 4000), '40.00%');
      expect(of('sold_quantity', 27.5), '27.5');
      expect(of('average_sitting', 75), '1:15');
      expect(of('average_invoice', null), '—');
    });

    test('الحقول', () {
      String of(String id, Object? v) => jod.field(registry.field(id)!, v);
      expect(of('date', DateTime(2026, 12, 7)), '2026-12-07');
      expect(of('month', DateTime(2026, 12)), '2026-12');
      expect(of('exchange_rate', 1.0), '1');
      expect(of('customer', null), '—');
    });
  });

  group('أعمدة الجدول', () {
    ReportGridLayout initial() => ReportGridLayout.initial(
        const ['a', 'b', 'c', 'cost'], const ['a', 'b', 'c']);

    test('المثبَّت أولاً، والباقي بترتيبه', () {
      final layout = initial().withPinned('c', pinned: true).moved('b', 0);
      expect(layout.visible, ['c', 'b', 'a']);
    });

    test('آخر عمود ظاهر لا يُخفى', () {
      var layout = initial();
      for (final id in ['a', 'b', 'c']) {
        layout = layout.withVisible(id, visible: false);
      }
      expect(layout.visible, ['c']);
    });

    test('المحفوظ لا يعيد عموداً حُجب، ويقبل الجديد بحالته الافتراضية', () {
      final saved = initial()
          .withVisible('cost', visible: true)
          .withVisible('a', visible: false);
      final now = ReportGridLayout.initial(
          const ['a', 'b', 'c', 'd', 'e'], const ['a', 'b', 'c', 'd']);
      final layout = ReportGridLayout.tryDecode(saved.encode())!
          .reconciledWith(now);
      expect(layout.visible, ['b', 'c', 'd']);
      expect(layout.order, isNot(contains('cost')));
      expect(layout.isVisible('e'), isFalse);
    });

    test('نص تالف أو صيغة أحدث ← الافتراضي', () {
      expect(ReportGridLayout.tryDecode('{'), isNull);
      expect(ReportGridLayout.tryDecode('{"v":2}'), isNull);
      expect(ReportGridLayout.tryDecode('{"v":1,"order":5}'), isNull);
    });

    test('الحفظ على الجهاز لكل مستخدم على حدة', () async {
      SharedPreferences.setMockInitialValues({});
      final layout = initial().withPinned('b', pinned: true);
      await const DeviceReportGridLayoutStore(userId: 1).save('r', layout);
      expect(await const DeviceReportGridLayoutStore(userId: 1).load('r'),
          layout);
      expect(
          await const DeviceReportGridLayoutStore(userId: 2).load('r'), isNull);
      await const DeviceReportGridLayoutStore(userId: 1).save('r', null);
      expect(
          await const DeviceReportGridLayoutStore(userId: 1).load('r'), isNull);
    });

    test('التكلفة غائبة عن الأعمدة المتاحة بلا صلاحيتها', () {
      final report = registry.report('sales_main')!;
      List<String> ids(ReportAccess access) =>
          [for (final c in reportGridColumns(registry, report, access)) c.id];
      expect(ids(everything), containsAll(['sales_cost', 'gross_profit']));
      final limited = ids(ReportAccess(can: (code) => code != 'products_cost_view'));
      expect(limited, isNot(contains('sales_cost')));
      expect(limited, contains('sales_total'));
    });

    test('المجمَّع لا يعرض حقلاً خارج أعمدته', () {
      final report = registry.report('sales_by_branch')!;
      final fields = [
        for (final c in reportGridColumns(registry, report, everything))
          if (!c.isMeasure) c.id,
      ];
      expect(fields, ['branch']);
    });

    test('مثبَّت لا يترك مكاناً للتمرير يعود متحركاً', () {
      final columns = [
        for (final id in ['customer', 'branch', 'document'])
          ReportGridColumn.field(registry.field(id)!),
      ];
      final wide = ReportGridMetrics.fit(columns, pinned: 2, available: 1000);
      expect(wide.pinnedCount, 2);
      expect(wide.scrolls, isFalse);
      expect(wide.widths.reduce((a, b) => a + b), closeTo(1000, .01));
      final narrow = ReportGridMetrics.fit(columns, pinned: 2, available: 330);
      expect(narrow.pinnedCount, 1);
      expect(narrow.scrolls, isTrue);
    });
  });

  test('رأس المجموعة يميّز سجلين باسم واحد', () {
    final result = ReportResult(
      executionId: 'x',
      reportId: 'sales_main',
      extractedAt: DateTime(2026),
      currencyCode: 'JOD',
      decimalPlaces: 3,
      rows: const [
        {'customer': 'أحمد', 'customer.id': 1},
        {'customer': 'أحمد', 'customer.id': 2},
      ],
      rowCount: 2,
      page: 1,
      pageSize: 50,
      totals: const {},
      kpis: const {},
      subtotals: const [
        ReportSubtotal(
            keys: {'customer': 'أحمد', 'customer.id': 1},
            rowCount: 1,
            totals: {'sales_total': 10}),
        ReportSubtotal(
            keys: {'customer': 'أحمد', 'customer.id': 2},
            rowCount: 1,
            totals: {'sales_total': 20}),
      ],
    );
    final groups =
        reportGridLines(result, 'customer').whereType<ReportGridGroup>();
    expect([for (final g in groups) g.subtotal!.totals['sales_total']], [10, 20]);
  });

  test('تغيير الفرع يمسح المستودع التابع له ويبقي غيره', () {
    final draft = ReportFilterDraft.initial(
            registry.report('sales_main')!, DateTime(2026, 12, 27))
        .withValues('branch', [1], registry)
        .withValues('warehouse', [7], registry)
        .withValues('customer', [9], registry);
    final next = draft.withValues('branch', [2], registry);
    expect(next.valuesOf('branch'), [2]);
    expect(next.valuesOf('warehouse'), isEmpty);
    expect(next.valuesOf('customer'), [9]);
  });

  test('كل تقرير في المسجّل يُفتح بأعمدة وطلب يقبله المسجّل', () {
    final controller = reportsController();
    addTearDown(controller.dispose);
    for (final report in controller.reports) {
      controller.open(report.id);
      final session = controller.current!;
      final issues = registry.check(session.request(session.draft),
          access: controller.access, environment: controller.environment);
      expect(
        issues.where((i) => i.code != ReportIssueCode.missingFilter),
        isEmpty,
        reason: report.id,
      );
      expect(session.visibleColumns, isNotEmpty, reason: report.id);
    }
  });
}