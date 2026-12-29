// ت15: شاشة «التقارير» كما تفتحها الملاحة — الطلبات القديمة والجديدة،
// والصلاحيات، والبحث برقم المستند.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/domain/reporting/reporting.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/providers/screen_prefill.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';
import 'package:picpos_erp/presentation/widgets/manager_approval_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/reports_center_screen_fixture.dart';

Future<void> _request(
  WidgetTester tester,
  String category,
  String? report, [
  ScreenPrefill? prefill,
]) async {
  pendingPicposReport.request(
      categoryId: category, reportId: report, prefill: prefill);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    pendingPicposReport.clear();
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('كل معرّف من الـ51 يفتح تقريره أو شاشته، بلا رسالة منع',
      (tester) async {
    await pumpReportsScreen(tester);
    final center = reportsScreenCenter(tester);
    final opened = <String, String>{};
    for (final category in buildPicposReportCatalog(
        actions: PicposReportActions.inert, eInvoicePlatform: 'jofotara')) {
      for (final entry in category.mainReports) {
        if (entry.id == 'u_perms') continue;
        await _request(tester, category.id, entry.id);
        expect(center.blocked, isNull, reason: entry.id);
        opened[entry.id] = center.current!.definition.id;
      }
    }
    expect(opened, hasLength(50));
    expect(opened['sales_main'], 'sales_main');
    expect(opened['top_profitable'], 'profit_by_item');
    expect(opened['br_performance'], 'sales_by_branch');
    expect(opened['an_financial'], 'income_statement');
    expect(find.byType(ManagerApprovalDialog), findsNothing);

    // الحادي والخمسون شاشة المستخدمين، بصلاحيتها كما كان.
    await _request(tester, 'users', 'u_perms');
    expect(find.byType(ManagerApprovalDialog), findsOneWidget);
  });

  testWidgets('الطلب المكتوب قبل بناء الشاشة يُستهلك مرة واحدة',
      (tester) async {
    pendingPicposReport.request(categoryId: 'inventory', reportId: 'low_stock');
    await pumpReportsScreen(tester);
    expect(reportsScreenCenter(tester).current!.definition.id, 'low_stock');
    expect(pendingPicposReport.take(), isNull);
    // الفتح لا يستعلم: «عرض التقرير» هو الذي يستعلم.
    await _request(tester, 'returns', null);
    expect(reportsScreenCenter(tester).section, ReportSection.sales);
  });

  testWidgets('الستة المقفلة سابقاً: إطفاء كل مفتاح يغلق تقاريره وحدها',
      (tester) async {
    final rig = await pumpReportsScreen(tester);
    for (final (code, report) in [
      (PermissionCodes.reportsCustomers, 'cust_statement'),
      (PermissionCodes.reportsInventory, 'inv_current'),
      (PermissionCodes.reportsProducts, 'sales_by_item'),
      (PermissionCodes.reportsProfit, 'profit_by_item'),
      (PermissionCodes.reportsPurchases, 'purch_main'),
      (PermissionCodes.reportsShifts, 'cb_shifts'),
    ]) {
      rig.become(7, (c) => c != code);
      await tester.pumpAndSettle();
      final center = reportsScreenCenter(tester);
      expect(center.reports.map((r) => r.id), isNot(contains(report)),
          reason: code);
      expect(center.reports.map((r) => r.id), contains('sales_main'));
      await _request(tester, 'sales', report);
      expect(center.current, isNull, reason: code);
      expect(center.blocked!.code, ReportIssueCode.permissionDenied);
      expect(find.text('لا تملك صلاحية عرض هذه البيانات'), findsOneWidget);
    }
  });

  testWidgets('سحب الصلاحية والتقرير مفتوح يمسح نتيجته', (tester) async {
    final rig = await pumpReportsScreen(tester);
    await _request(tester, 'sales', 'sales_main');
    await tester.tap(find.byKey(const Key('report_run')));
    await tester.pumpAndSettle();
    expect(reportsScreenCenter(tester).current!.result, isNotNull);
    final before = reportsScreenCenter(tester);

    // إعادة قراءة الصلاحيات نفسها لا تُضيّع ما عُرض.
    rig.become(7, (_) => true);
    await tester.pumpAndSettle();
    expect(reportsScreenCenter(tester), same(before));
    expect(reportsScreenCenter(tester).current!.result, isNotNull);

    rig.become(7, (c) => c != PermissionCodes.reportsSales);
    await tester.pumpAndSettle();
    expect(reportsScreenCenter(tester), isNot(same(before)));
    expect(reportsScreenCenter(tester).current, isNull);
    expect(find.textContaining('9,271.550'), findsNothing);

    // مستخدم آخر على الجهاز نفسه لا يرث تقريراً مفتوحاً.
    rig.become(7, (_) => true);
    await tester.pumpAndSettle();
    await _request(tester, 'sales', 'sales_main');
    rig.become(8, (_) => true);
    await tester.pumpAndSettle();
    expect(reportsScreenCenter(tester).current, isNull);
  });

  testWidgets('تعبئة المساعد: الفترة والعميل ثم التنفيذ', (tester) async {
    final rig = await pumpReportsScreen(tester);
    await _request(
      tester,
      'customers',
      'cust_behavior',
      ScreenPrefill(
        range: DateTimeRange(
            start: DateTime(2026, 2), end: DateTime(2026, 2, 28, 23, 59, 59)),
      ),
    );
    final run = rig.engine.requests.single;
    expect(run.reportId, 'sales_by_customer');
    expect(run.period, ReportPeriod(DateTime(2026, 2), DateTime(2026, 2, 28)));

    // خيار الاختبار الوحيد اسمه «خيار».
    await _request(tester, 'customers', 'cust_statement',
        const ScreenPrefill(partyQuery: 'الخيار', partyKind: 'customer'));
    expect(rig.engine.requests, hasLength(1),
        reason: 'اسم بلا مطابق لا يُنفَّذ به');
    expect(find.textContaining('اختر الاسم المطلوب'), findsOneWidget);
    await _request(tester, 'customers', 'cust_statement',
        const ScreenPrefill(partyQuery: 'خيار', partyKind: 'customer'));
    expect(rig.engine.requests.last.filters['customer'], [5]);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('رقم المستند من خانة القائمة ومن الشريط يفتح المستند',
      (tester) async {
    final rig = await pumpReportsScreen(tester);
    await tester.enterText(
        find.byKey(const Key('report_list_search')), '100457');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report_find_document')));
    await tester.pumpAndSettle();
    expect(rig.documents.opened, [('sales_main', 100457)]);
    expect(find.byKey(const Key('report_document')), findsOneWidget);
    await tester.tap(find.text('عودة إلى التقرير'));
    await tester.pumpAndSettle();

    await _request(tester, kReportDocumentRequest, '100458');
    expect(rig.documents.opened.last, ('sales_main', 100458));
    await tester.tap(find.text('عودة إلى التقرير'));
    await tester.pumpAndSettle();

    await _request(tester, kReportDocumentRequest, '999');
    expect(rig.documents.opened, hasLength(2));
    expect(find.textContaining('ضمن ما يحق لك عرضه'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('عمليتان كان مدخلهما الكتالوج السابق وحده باقيتان مع تقريريهما',
      (tester) async {
    await pumpReportsScreen(tester);
    const count = Key('report_open_stocktake');
    const settle = Key('report_open_delivery_settlement');
    await _request(tester, 'inventory', 'inv_stocktake');
    expect(find.byKey(count), findsOneWidget);
    expect(find.byKey(settle), findsNothing);
    await _request(tester, 'cashbox', 'cb_delivery');
    expect(find.byKey(settle), findsOneWidget);
    expect(find.byKey(count), findsNothing);
    await _request(tester, 'sales', 'sales_main');
    expect(find.byKey(settle), findsNothing);
  });

  testWidgets('البحث بالاسم يجد في الأقسام كلها، وEnter يفتح الأول',
      (tester) async {
    await pumpReportsScreen(tester);
    final field = find.byKey(const Key('report_list_search'));
    await tester.enterText(field, 'ميزان المراجعه');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report_tile_trial_balance')),
        findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(reportsScreenCenter(tester).current!.definition.id, 'trial_balance');

    await tester.enterText(field, 'لا وجود له');
    await tester.pumpAndSettle();
    expect(find.text('لا تقرير بهذا الاسم'), findsOneWidget);
  });
}
