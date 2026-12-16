import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_admin/reports/report_data.dart';
import 'package:picpos_admin/screens/reports_page.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'reports_fixture.dart';
import 'support.dart';

const _reportsTab = 2;
const _unavailable = 'لا تملك صلاحية هذا التقرير أو لم يصل بعد';

Future<void> _open(
  WidgetTester tester,
  List<SignedPayload> items, {
  String locale = 'ar',
  double scale = 1.0,
  Size size = kPhone,
  int rejected = 0,
}) async {
  setSurface(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    PicPosAdminApp(
      settings: PicPosAppSettings(locale: Locale(locale)),
      session: sessionWith(items, rejected: rejected),
      startInShell: true,
      initialDestination: _reportsTab,
    ),
  );
  await tester.pumpAndSettle();
}

/// Scrolls the report list to the bottom, failing on any layout exception.
Future<void> _scrollAll(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'scroll step $i');
  }
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('month section: month figures with today beside, each with its basis', (tester) async {
    await _open(tester, allBranchesItems());
    expect(find.byType(ReportsPage), findsOneWidget);
    // Month figures come from kpi.month / profit.month, never from today's.
    for (final v in ['120,500.250', '321', '40,100.125', '12.930', '25,000.375']) {
      expect(find.widgetWithText(AmountText, v), findsOneWidget, reason: v);
    }
    // Today's figures sit beside them (kpi.today / profit.today).
    for (final v in ['3,210.500', '9', '1,000.750', '2.500', '800.125']) {
      expect(find.widgetWithText(AmountText, v), findsOneWidget, reason: 'today $v');
    }
    // The basis, period and scope are written under the number.
    expect(find.text('قبل الضريبة · الشهر حتى آخر تحديث · كل الفروع'), findsOneWidget, reason: 'returns month');
    expect(find.text('قبل الضريبة · اليوم حتى آخر تحديث · كل الفروع'), findsOneWidget, reason: 'returns today');
    expect(find.text('صافي بعد المرتجعات، قبل الضريبة · الشهر حتى آخر تحديث · كل الفروع'), findsOneWidget);
    expect(find.text('قبل ضريبة الدخل · الشهر حتى آخر تحديث · كل الفروع'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('branches: sorted by sales, highest first, with names and basis', (tester) async {
    await _open(tester, allBranchesItems());
    await tester.scrollUntilVisible(find.byKey(const ValueKey('branch.2')), 200, scrollable: find.byType(Scrollable).first);
    final north = tester.getTopLeft(find.byKey(const ValueKey('branch.2'))).dy;
    final main = tester.getTopLeft(find.byKey(const ValueKey('branch.1'))).dy;
    expect(north, lessThan(main), reason: '150,000 comes before 90,000');
    expect(find.widgetWithText(AmountText, '150,000.000'), findsOneWidget);
    expect(find.textContaining('300 فاتورة · إجمالي الفواتير بعد الضريبة، الأساس كما يحسبه المكتب · الشهر حتى آخر تحديث · فرع الشمال'), findsOneWidget);
  });

  testWidgets('reps: sales, returns and collections with their bases', (tester) async {
    await _open(tester, allBranchesItems());
    await tester.scrollUntilVisible(find.text('مندوب ألف'), 200, scrollable: find.byType(Scrollable).first);
    await tester.scrollUntilVisible(find.widgetWithText(AmountText, '4,000.000'), 200, scrollable: find.byType(Scrollable).first);
    for (final v in ['5,000.000', '100.000', '4,000.000']) {
      expect(find.widgetWithText(AmountText, v), findsOneWidget, reason: v);
    }
    expect(find.text('مقبوضات الخزينة المنسوبة للمندوب · الشهر حتى آخر تحديث · كل الفروع'), findsOneWidget);
    expect(find.textContaining('50 فاتورة · إجمالي فواتير المندوب بعد الضريبة'), findsOneWidget);
  });

  testWidgets('balances: receivables and payables, four ageing bands, top 20', (tester) async {
    await _open(tester, allBranchesItems());
    await tester.scrollUntilVisible(find.byKey(const ValueKey('parties.payables.age3')), 300, scrollable: find.byType(Scrollable).first);
    for (final id in ['receivables', 'payables']) {
      expect(find.byKey(ValueKey('parties.$id.total')), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('parties.$id.age$i')), findsOneWidget, reason: '$id band $i');
      }
    }
    // Receivables are customers' balances, payables the suppliers': not swapped.
    final receivables = find.byKey(const ValueKey('parties.receivables.total'));
    expect(find.descendant(of: receivables, matching: find.text('70,000.000')), findsOneWidget);
    final payables = find.byKey(const ValueKey('parties.payables.total'));
    expect(find.descendant(of: payables, matching: find.text('33,000.000')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('parties.payables.age3')), matching: find.text('4,000.000')), findsOneWidget);
    expect(find.text('عميل كبير'), findsOneWidget);
    expect(find.text('مورد ألف'), findsOneWidget);
    expect(find.text('الرصيد الكامل للطرف · حتى آخر تحديث · كل الفروع'), findsWidgets);
  });

  testWidgets('a user limited to a branch never sees «كل الفروع»', (tester) async {
    await _open(tester, branchItems(2), size: const Size(411, 4000));
    expect(find.text('كل الفروع'), findsNothing);
    expect(find.byKey(const Key('reports.scope.all')), findsNothing);
    expect(find.byKey(const Key('reports.scope.branch:2')), findsOneWidget);
    expect(find.text('فرع 2'), findsWidgets, reason: 'no branch name reached this user');
    expect(find.widgetWithText(AmountText, '55,555.000'), findsOneWidget);
    expect(find.text('قبل الضريبة · الشهر حتى آخر تحديث · فرع 2'), findsOneWidget);
    // The company-wide tables never reached this user: they say so.
    expect(find.text(_unavailable), findsNWidgets(2));
    expect(find.text('أداء الفروع'), findsOneWidget);
  });

  testWidgets('an all-branches user can pick a branch and sees that branch\'s figures', (tester) async {
    await _open(tester, allBranchesItems());
    expect(find.byKey(const Key('reports.scope.all')), findsOneWidget);
    await tester.tap(find.byKey(const Key('reports.scope.branch:2')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AmountText, '55,555.000'), findsOneWidget);
    expect(find.widgetWithText(AmountText, '120,500.250'), findsNothing);
    // The branch's name comes from branches.performance.
    expect(find.text('قبل الضريبة · الشهر حتى آخر تحديث · فرع الشمال'), findsOneWidget);
  });

  testWidgets('a snapshot older than 15 minutes shows «بيانات قديمة»; a fresh one does not', (tester) async {
    await _open(tester, allBranchesItems(asOf: DateTime.now().toUtc().subtract(const Duration(minutes: 16))));
    expect(find.text('بيانات قديمة'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, allBranchesItems(asOf: DateTime.now().toUtc().subtract(const Duration(minutes: 14))));
    expect(find.text('بيانات قديمة'), findsNothing);
  });

  testWidgets('a section without a snapshot is hidden behind the message', (tester) async {
    await _open(tester, [
      snap(SnapshotKinds.kpiMonth, 'all', {'netSales': '9.000', 'invoiceCount': 1, 'grossProfit': '1.000', 'returns': '0.000'}),
    ], size: const Size(411, 4000));
    expect(find.widgetWithText(AmountText, '9.000'), findsOneWidget);
    // Branches, reps and balances: three sections, three messages.
    expect(find.text(_unavailable), findsNWidgets(3));
    // Net profit has no snapshot: its line is not drawn as «—».
    expect(find.text('صافي الربح'), findsNothing);
    expect(find.text('—'), findsNothing);
  });

  testWidgets('no report snapshot at all: an empty state, no figures', (tester) async {
    await _open(tester, const []);
    expect(find.text('الجهاز غير مربوط بعد'), findsOneWidget, reason: 'an unpaired phone');
    expect(find.byType(AmountText), findsNothing);
    // A paired phone that received no report snapshot says so instead.
    final paired = sessionWith(const [])
      ..client = CloudManageClient(
        transport: FakeTransport(TransportKind.cloud, handler: (_) => const ApiResponse(404, '{}')),
        headers: const ApiHeaderBuilder(appVersion: 'widget-test'),
      );
    await tester.pumpWidget(
      PicPosAdminApp(
        key: UniqueKey(),
        settings: PicPosAppSettings(locale: const Locale('ar')),
        session: paired,
        startInShell: true,
        initialDestination: _reportsTab,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('لا توجد تقارير وصلت لهذا الحساب بعد'), findsOneWidget);
    expect(find.byType(AmountText), findsNothing);
  });

  testWidgets('the 30-day chart slot is built but hidden', (tester) async {
    expect(kShowSalesTrend, isFalse);
    await _open(tester, allBranchesItems());
    await _scrollAll(tester);
    expect(find.text('مبيعات آخر 30 يوماً'), findsNothing);
  });

  group('RTL / LTR and font scale: no overflow, floors kept', () {
    for (final locale in ['ar', 'en']) {
      for (final scale in [.85, 1.0, 1.3]) {
        for (final size in [const Size(360, 640), kPhone]) {
          testWidgets('$locale ×$scale ${size.width.toInt()}', (tester) async {
            await _open(tester, allBranchesItems(), locale: locale, scale: scale, size: size);
            expect(
              Directionality.of(tester.element(find.byType(ReportsPage))),
              locale == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            );
            expect(tester.takeException(), isNull);
            await _scrollAll(tester);
            for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
              final px = rich.text.style?.fontSize;
              expect(px == null || px >= 12, isTrue, reason: 'font ${rich.text.toPlainText()} is $px');
            }
          });
        }
      }
    }

    testWidgets('tablet keeps the page header', (tester) async {
      await _open(tester, allBranchesItems(), size: kTablet);
      expect(find.byType(PicPosPageHeader), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _scrollAll(tester);
    });
  });
}
