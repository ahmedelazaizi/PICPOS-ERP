// ت14: المصمم كما يستعمله المستخدم — اختيار من قوائم، ثم حفظ وفتح.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_header_actions.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/reports_center_screen_fixture.dart';

Finder _chip(String kind, String id) =>
    find.byKey(ValueKey('report_design_${kind}_$id'));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

/// إجراء فوق النتائج: ظاهر، أو في قائمة «مزيد» حين يضيق الشريط.
Future<void> _action(WidgetTester tester, String key, String label) async {
  final direct = find.byKey(Key(key));
  if (direct.evaluate().isNotEmpty) return _tap(tester, direct);
  await _tap(tester, find.byKey(PicPosHeaderActionsBar.overflowKey).last);
  await _tap(tester, find.text(label).last);
}

Future<bool> _offers(WidgetTester tester, String key, String label) async {
  if (find.byKey(Key(key)).evaluate().isNotEmpty) return true;
  final more = find.byKey(PicPosHeaderActionsBar.overflowKey);
  if (more.evaluate().isEmpty) return false;
  await _tap(tester, more.last);
  final offered = find.text(label).evaluate().isNotEmpty;
  await tester.tapAt(const Offset(5, 760));
  await tester.pumpAndSettle();
  return offered;
}

void main() {
  setUp(() {
    pendingPicposReport.clear();
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('تصميم ثم حفظ ثم فتح ثم تعديل: الشكل نفسه في كل مرة',
      (tester) async {
    final rig = await pumpReportsScreen(tester);
    await _tap(tester, find.byKey(const Key('report_design')));

    // لا مدخل نص حر في المصمم.
    expect(
        find.descendant(
            of: find.byType(Dialog), matching: find.byType(TextField)),
        findsNothing);
    await _tap(tester, _chip('row', 'branch'));
    expect(_chip('column', 'document'), findsNothing,
        reason: 'صف لكل فرع لا عمود مستند له');
    for (final id in [
      'sales_before_tax', 'sales_tax', 'sales_paid', 'sales_remaining', //
    ]) {
      await _tap(tester, _chip('measure', id));
    }
    await _tap(tester, find.text('عرض التقرير').last);

    var center = reportsScreenCenter(tester);
    final request = rig.engine.requests.single;
    expect(request.reportId, 'sales_documents');
    expect(request.groupBy, ['branch']);
    expect(request.measures, ['sales_total']);
    expect(center.current!.result!.totals['sales_total'], 9271550);
    expect(center.current!.result!.rows, hasLength(3));

    await _action(tester, 'report_save_view', 'حفظ العرض');
    expect(find.text('حفظ التقرير المخصص'), findsOneWidget);
    expect(find.byKey(const Key('report_view_default')), findsNothing);
    await tester.enterText(
        find.byKey(const Key('report_view_name')), 'مبيعات الفروع عندي');
    await _tap(tester, find.text('حفظ'));
    final saved = rig.library.views.values.single;
    expect(saved.reportId, 'sales_documents');
    expect(saved.config.rows, ['branch']);
    expect(find.text('مبيعات الفروع عندي'), findsWidgets);

    // تقرير آخر، ثم فتح المحفوظ من نافذته.
    center.open('sales_summary');
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('report_saved_views')));
    await _tap(tester, find.text('مبيعات الفروع عندي'));
    center = reportsScreenCenter(tester);
    expect(center.current!.title, 'مبيعات الفروع عندي');
    expect(center.current!.definition.groupBy, ['branch']);
    expect(center.current!.result!.rows, hasLength(3));

    await _action(tester, 'report_design_edit', 'تعديل التصميم');
    expect(tester.widget<FilterChip>(_chip('row', 'branch')).selected, isTrue);
    expect(tester.widget<FilterChip>(_chip('measure', 'sales_total')).selected,
        isTrue);
    expect(tester.widget<FilterChip>(_chip('measure', 'sales_tax')).selected,
        isFalse);
    await _tap(tester, _chip('measure', 'sales_tax'));
    await _tap(tester, find.text('عرض التقرير').last);
    expect(rig.engine.requests.last.measures, ['sales_total', 'sales_tax']);
    expect(center.current!.saved!.id, saved.id,
        reason: 'الحفظ بعد التعديل فوق المحفوظ نفسه');
  });

  testWidgets('التكلفة غائبة بلا صلاحيتها، والمصدر المحجوب لا يُعرض',
      (tester) async {
    await pumpReportsScreen(tester,
        can: (c) =>
            c != PermissionCodes.productsCostView &&
            c != PermissionCodes.reportsPurchases);
    await _tap(tester, find.byKey(const Key('report_design')));
    expect(_chip('measure', 'sales_total'), findsOneWidget);
    for (final id in ['sales_cost', 'gross_profit', 'gross_margin']) {
      expect(_chip('measure', id), findsNothing, reason: id);
    }
    await _tap(tester, find.byKey(const Key('report_design_source')));
    expect(find.text('أصناف فواتير المبيعات'), findsWidgets);
    expect(find.text('أصناف فواتير المشتريات'), findsNothing);
  });

  testWidgets('بلا reports_design: لا مدخل في المركز، وشاشته تقول السبب',
      (tester) async {
    bool can(String code) => code != PermissionCodes.reportsDesign;
    await pumpReportsScreen(tester, can: can);
    expect(find.byKey(const Key('report_design')), findsNothing);

    // تقرير مخصص شورك معه يُفتح ولا يُعدَّل ولا يُحفظ.
    final center = reportsScreenCenter(tester)
      ..openCustom(
          'sales_documents',
          const ReportViewConfig(
              rows: ['branch'], order: ['branch', 'sales_total']));
    await center.run();
    await tester.pumpAndSettle();
    expect(center.current!.result, isNotNull);
    expect(await _offers(tester, 'report_print', 'طباعة'), isTrue);
    expect(await _offers(tester, 'report_design_edit', 'تعديل التصميم'), isFalse);
    expect(await _offers(tester, 'report_save_view', 'حفظ العرض'), isFalse);

    await pumpReportsScreen(tester, can: can, designer: true);
    expect(find.text('لا تملك صلاحية تصميم التقارير'), findsOneWidget);
  });

  testWidgets('شاشة التصميم تبدأ بالمصمم ولا تسرق طلب الشريط',
      (tester) async {
    pendingPicposReport.request(categoryId: 'sales', reportId: 'sales_main');
    await pumpReportsScreen(tester, designer: true);
    expect(find.byKey(const Key('report_design_source')), findsOneWidget);
    expect(pendingPicposReport.take()?.reportId, 'sales_main');
  });

  test('كل مصدر في المصمم تقرير جاهز عليه، بصلاحياته نفسها', () {
    final registry = ReportRegistry.standard;
    for (final s in customReportSources()) {
      final base = registry.report(s.datasetId)!;
      expect(base.permissions, registry.report(s.templateId)!.permissions);
      expect(registry.definitions, isNot(contains(base)),
          reason: 'أساس المصمم ليس تقريراً في القوائم');
    }
    expect(customReportSources().map((s) => s.datasetId),
        isNot(contains('ledger_accounts')));
  });
}
