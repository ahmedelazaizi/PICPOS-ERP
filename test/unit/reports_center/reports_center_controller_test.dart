import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/reports_center/shell/report_session.dart';
import 'package:picpos_erp/presentation/reports_center/shell/reports_center_controller.dart';

import '../../helpers/reports_center_fixture.dart';

void main() {
  late FakeReportEngine engine;
  late ReportsCenterController controller;

  setUp(() {
    engine = FakeReportEngine();
    controller = reportsController(engine: engine)..open('sales_main');
  });
  tearDown(() => controller.dispose());

  ReportSession session() => controller.current!;
  void filterBranch(int id) => controller.setDraft(
      session().draft.withValues('branch', [id], controller.registry));

  test('الفتح وتغيير الفلاتر لا يستعلمان', () async {
    filterBranch(2);
    controller.setDraft(session().draft.withPeriod(from: DateTime(2026, 11)));
    controller.resetFilters();
    await pumpEventQueue();
    expect(engine.requests, isEmpty);
    expect(session().result, isNull);
  });

  test('الفرز والصفحات بالفلاتر المطبَّقة لا بالمعدَّلة', () async {
    await controller.run();
    filterBranch(2);
    expect(session().hasPendingFilters, isTrue);
    controller.toggleSort('sales_total');
    await pumpEventQueue();
    expect(engine.requests.last.filters, isEmpty);
    await controller.run();
    expect(engine.requests.last.filters, {'branch': [2]});
    expect(session().hasPendingFilters, isFalse);
  });

  test('الفترة المقلوبة تُرفض بلا استعلام وتبقى النتيجة السابقة', () async {
    await controller.run();
    controller.setDraft(session().draft.withPeriod(from: DateTime(2027)));
    await controller.run();
    expect(engine.requests, hasLength(1));
    expect(session().issues.single.code, ReportIssueCode.invertedPeriod);
    expect(session().result, isNotNull);
  });

  test('فرع خارج النطاق يُرفض بلا استعلام', () async {
    controller = reportsController(
      engine: engine,
      access: ReportAccess(can: (_) => true, allowedBranchIds: {2}),
    )..open('sales_main');
    filterBranch(1);
    await controller.run();
    expect(engine.requests, isEmpty);
    expect(session().issues.single.code, ReportIssueCode.branchOutOfScope);
  });

  test('خيارات الفرع مقصورة على النطاق ولو أعاد المصدر غيرها', () async {
    controller = reportsController(
      access: ReportAccess(can: (_) => true, allowedBranchIds: {2}),
    )..open('sales_main');
    final options = await controller.loadOptions(
        controller.registry.filter('branch')!, session().draft);
    expect([for (final o in options) o.value], [2]);
  });

  test('الفشل يمسح الأرقام السابقة، والإعادة تنفّذ الطلب نفسه', () async {
    await controller.run();
    engine.respond = (_) => throw StateError('انقطع');
    controller.setSearch('نور');
    await pumpEventQueue();
    expect(session().status, ReportRunStatus.failed);
    expect(session().result, isNull);
    engine.respond = (r) async => mockupResult(r);
    await controller.retry();
    expect(engine.requests.last.search, 'نور');
    expect(session().status, ReportRunStatus.ready);
  });

  test('رفض الصلاحية من المنفّذ حالة مستقلة عن الفشل', () async {
    engine.respond = (_) => throw ReportRejected(
        const [ReportIssue(ReportIssueCode.permissionDenied, 'sales_main')]);
    await controller.run();
    expect(session().status, ReportRunStatus.denied);
  });

  test('نتيجة متأخرة لا تستبدل الأحدث', () async {
    final slow = Completer<ReportResult>();
    engine.respond = (_) => slow.future;
    unawaited(controller.run());
    await pumpEventQueue();
    engine.respond = (r) async => mockupResult(r);
    filterBranch(2);
    await controller.run();
    final latest = session().result;
    slow.complete(mockupResult(engine.requests.first));
    await pumpEventQueue();
    expect(session().result, same(latest));
  });

  test('العودة إلى تقرير تعيد فلاتره ونتيجته بلا استعلام', () async {
    filterBranch(2);
    await controller.run();
    controller
      ..open('sales_summary')
      ..open('sales_main');
    expect(session().draft.valuesOf('branch'), [2]);
    expect(session().result, isNotNull);
    expect(engine.requests, hasLength(1));
  });

  test('الفتح المباشر لتقرير محجوب أو مجهول لا يفتح شيئاً', () {
    controller = reportsController(
        access: ReportAccess(can: (code) => code != 'reports_profit'));
    controller.open('profit_by_item');
    expect(controller.current, isNull);
    expect(controller.blocked!.code, ReportIssueCode.permissionDenied);
    controller.open('لا وجود له');
    expect(controller.blocked!.code, ReportIssueCode.unknownReport);
  });

  test('الفرز المتعدد والتجميع: عمود المجموعة أول الفرز دائماً', () async {
    await controller.run();
    controller
      ..toggleSort('branch')
      ..toggleSort('sales_total', additive: true)
      ..toggleSort('sales_total', additive: true);
    List<String> sort() => [
          for (final s in engine.requests.last.sort!)
            '${s.id}${s.descending ? '↓' : '↑'}',
        ];
    await pumpEventQueue();
    expect(sort(), ['branch↑', 'sales_total↓']);
    controller
      ..toggleSort('date')
      ..setGroupBy('branch');
    await pumpEventQueue();
    expect(sort(), ['branch↑', 'date↑']);
    expect(engine.requests.last.subtotalBy, ['branch']);
  });

  test('إخفاء عمود يسقط فرزه وتجميعه، والتثبيت لا يعيد الاستعلام', () async {
    await controller.run();
    controller
      ..setGroupBy('branch')
      ..toggleSort('customer');
    await pumpEventQueue();
    final before = engine.requests.length;
    controller.setLayout(session().layout.withPinned('customer', pinned: true));
    await pumpEventQueue();
    expect(engine.requests, hasLength(before));
    controller.setLayout(session()
        .layout
        .withVisible('branch', visible: false)
        .withVisible('customer', visible: false));
    await pumpEventQueue();
    final request = engine.requests.last;
    expect(engine.requests, hasLength(before + 1));
    expect(request.columns, isNot(contains('customer')));
    expect(request.sort, isEmpty);
    expect(request.subtotalBy, isEmpty);
    expect(
        controller.registry.check(request,
            access: controller.access, environment: controller.environment),
        isEmpty);
  });

  test('الأعمدة المحفوظة تعود في متحكم جديد، وأول طلب يستعملها', () async {
    final layouts = MemoryLayoutStore();
    controller = reportsController(layouts: layouts)..open('sales_main');
    await session().layoutLoaded;
    controller.setLayout(session()
        .layout
        .withVisible('payment_method', visible: false)
        .withPinned('document', pinned: true));
    await pumpEventQueue();

    controller = reportsController(engine: engine, layouts: layouts)
      ..open('sales_main');
    await controller.run();
    expect(engine.requests.single.columns, isNot(contains('payment_method')));
    expect(session().layout.pinned, {'document'});
  });

  test('«لايت» بلا فروع لا يعرض فلتر الفرع', () {
    controller = reportsController(
        environment: reportEnvironment(lite: true, features: false));
    final report = controller.registry.report('sales_main')!;
    expect(controller.filtersOf(report).map((f) => f.id),
        isNot(contains('branch')));
  });
}