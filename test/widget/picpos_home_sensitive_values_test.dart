// الرئيسية العامّة (PicPos): القيمُ الحسّاسةُ مقفلةٌ ولا تُستعلَم بلا صلاحيّة
// (قرارا المالك Q3/Q4)، والإجراءاتُ السريعةُ ترشَّح بشاشات المستخدم (Q8)،
// وقائمةُ الفروع بنطاقه، والتنبيهاتُ خلف بوّاباتها (Q14).
//
// الخدمةُ زائفةٌ تعدّ نداءاتها: «بلا صلاحيّةٍ ⇒ صفرُ نداء» هو العقدُ المختبَر،
// لا مجرّدُ إخفاء الرقم.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/finance_dashboard_providers.dart';
import 'package:picpos_erp/data/providers/manufacturing_providers.dart'
    show branchListProvider;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/dashboard_picpos/screens/dashboard_picpos_screen.dart';
import 'package:picpos_erp/presentation/dashboard_picpos/widgets/home_alerts_panel.dart'
    show homePendingApprovalsProvider;
import 'package:picpos_erp/presentation/widgets/notifications/providers/notification_provider.dart';

import '../support/home_finance_fake.dart';
import 'analytics/fin_test_support.dart' show setUiLocale;

class _LowStock extends Fake implements ProductEntity {}

db.Branche _branch(int id, String name) => db.Branche(
      id: id,
      name: name,
      isActive: true,
      isSystemDefault: false,
      rowVersion: 1,
    );

final _fmt = NumberFormat('#,##0.000', 'ar');

void main() {
  late db.AppDatabase testDb;
  setUpAll(() async {
    testDb = db.AppDatabase.forTesting();
    await testDb.customSelect('select 1').get();
  });

  /// يركّب الرئيسية بمستخدمٍ يملك [perms] فقط وشاشاتٍ مسموحةٍ [allowed].
  Future<HomeFinanceFake> pumpHome(
    WidgetTester tester, {
    List<String> perms = const [],
    List<int> allowed = const [0],
    BranchScope scope = const BranchScope.fullAccess(),
    List<db.Branche> branches = const [],
    int lowStock = 0,
    int approvals = 0,
    int unread = 0,
    void Function(int)? onNavigate,
  }) async {
    setUiLocale(english: false);
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = HomeFinanceFake();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(testDb),
        financeDashboardServiceProvider.overrideWithValue(fake),
        financeActorIdProvider.overrideWithValue(1),
        hasPermissionProvider.overrideWith((ref, c) async => perms.contains(c)),
        userAllowedScreensProvider.overrideWith((ref) async => allowed),
        branchScopeProvider.overrideWith((ref) async => scope),
        branchListProvider.overrideWith((ref) async => branches),
        lowStockProductsProvider.overrideWith(
            (ref) => Stream.value([for (var i = 0; i < lowStock; i++) _LowStock()])),
        homePendingApprovalsProvider.overrideWith((ref) async => approvals),
        unreadNotificationsCountProvider.overrideWith((ref) => Stream.value(unread)),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: DashboardPicposScreen(onNavigate: onNavigate)),
      ),
    ));
    // drift (قائمة البدء) غيرُ متزامنٍ حقيقيّاً — خارج الساعة الوهميّة.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return fake;
  }

  Finder key(String k) => find.byKey(Key(k));

  testWidgets('بطاقاتُ الرئيسية بخانات العملة: ٣ للدينار و٢ للجنيه',
      (tester) async {
    addTearDown(() => AppConstants.setCurrency('JOD'));
    for (final (code, receivables) in [
      ('JOD', '12,400.000'),
      ('EGP', '12,400.00'),
    ]) {
      AppConstants.setCurrency(code);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpHome(tester, perms: [PermissionCodes.dashboardFinanceView]);
      expect(
          find.descendant(
              of: key('home_kpi_receivables'),
              matching: find.text(receivables)),
          findsOneWidget,
          reason: code);
    }
  });

  group('بلا أكواد: بطاقاتٌ مقفلة وصفرُ استعلام', () {
    testWidgets('الأربعُ مقفلةٌ، لا قيمةَ ولا نداءَ للخدمة ولا ديالوج مدير',
        (tester) async {
      final fake = await pumpHome(tester);

      for (final id in ['receivables', 'payables', 'cash', 'invoices']) {
        expect(key('home_kpi_${id}_locked'), findsOneWidget, reason: id);
        expect(key('home_kpi_$id'), findsNothing, reason: id);
      }
      expect(find.text('غير متاح'), findsNWidgets(4));
      expect(find.textContaining(_fmt.format(12400)), findsNothing);
      expect(find.textContaining(_fmt.format(48700)), findsNothing);
      expect(find.text('---'), findsNothing);
      expect(fake.totalCalls, 0,
          reason: 'القفلُ يمنع الاستعلام نفسَه لا عرضَه فقط');

      await tester.tap(key('home_kpi_cash_locked'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('تصريح المسؤول مطلوب'), findsNothing,
          reason: 'فتحُ المدير لدقيقتين أُلغي (قرار Q3)');
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('بلا رابط «الأداء المالي»', (tester) async {
      await pumpHome(tester, allowed: [0, 88]);
      expect(key('home_finance_link'), findsNothing);
    });
  });

  group('بالأكواد: القيمُ تظهر', () {
    testWidgets('dashboard_finance_view وحدَه: ذمم وفواتير، والنقدُ مقفل',
        (tester) async {
      final fake = await pumpHome(tester,
          perms: [PermissionCodes.dashboardFinanceView]);

      expect(key('home_kpi_receivables'), findsOneWidget);
      expect(key('home_kpi_payables'), findsOneWidget);
      expect(key('home_kpi_invoices'), findsOneWidget);
      expect(key('home_kpi_cash_locked'), findsOneWidget);
      expect(find.textContaining(_fmt.format(12400)), findsOneWidget);
      expect(find.textContaining(_fmt.format(3150)), findsOneWidget);
      expect(find.text('37'), findsOneWidget);
      expect(fake.cashCalls, 0, reason: 'النقدُ بكودٍ آخر: لا استعلام');
      expect(fake.partyCalls, 1);
    });

    testWidgets('treasury_balance_view وحدَه: النقدُ يظهر والذمم مقفلة',
        (tester) async {
      final fake = await pumpHome(tester,
          perms: [PermissionCodes.treasuryBalanceView]);

      expect(find.textContaining(_fmt.format(48700)), findsOneWidget);
      expect(key('home_kpi_receivables_locked'), findsOneWidget);
      expect(key('home_kpi_payables_locked'), findsOneWidget);
      expect(key('home_kpi_invoices_locked'), findsOneWidget);
      expect(fake.partyCalls, 0);
      expect(fake.summaryCalls, 0);
      expect(fake.cashCalls, 1);
    });

    testWidgets('الكودان: رابطُ الأداء المالي يظهر ويفتح الشاشة 88',
        (tester) async {
      final nav = <int>[];
      await pumpHome(tester,
          perms: [
            PermissionCodes.dashboardFinanceView,
            PermissionCodes.treasuryBalanceView,
          ],
          allowed: [0, 88],
          onNavigate: nav.add);

      expect(find.text('غير متاح'), findsNothing);
      await tester.tap(key('home_finance_link'));
      await tester.pump();
      expect(nav, [88]);
    });

    testWidgets('الرابط مخفيٌّ إن لم تكن الشاشةُ ضمن المسموح رغم الكود',
        (tester) async {
      await pumpHome(tester,
          perms: [PermissionCodes.dashboardFinanceView], allowed: [0]);
      expect(key('home_finance_link'), findsNothing);
    });
  });

  group('الإجراءات السريعة تُرشَّح بالشاشات المسموحة', () {
    testWidgets('مسموحٌ 4/8/11 فقط ⇒ ثلاثةُ مفاتيح لا غير', (tester) async {
      final nav = <int>[];
      await pumpHome(tester, allowed: [0, 4, 8, 11], onNavigate: nav.add);

      expect(key('home_action_add_product'), findsOneWidget);
      expect(key('home_action_inventory'), findsOneWidget);
      expect(key('home_action_reports'), findsOneWidget);
      for (final k in [
        'sales',
        'purchases',
        'sales_returns',
        'purchase_returns',
        'manufacturing'
      ]) {
        expect(key('home_action_$k'), findsNothing, reason: k);
      }
      await tester.tap(key('home_action_add_product'));
      expect(nav, [4]);
    });

    testWidgets('لا شاشاتٍ مسموحة ⇒ لا مفاتيح', (tester) async {
      await pumpHome(tester, allowed: const []);
      expect(find.byWidgetPredicate(
          (w) => w.key.toString().contains('home_action_')), findsNothing);
    });
  });

  group('قائمة الفروع بنطاق المستخدم', () {
    final all = [
      _branch(1, 'فرع الشمال'),
      _branch(2, 'فرع الجنوب'),
      _branch(3, 'فرع الشرق'),
    ];

    testWidgets('نطاقٌ مقيَّد ⇒ فرعُه فقط', (tester) async {
      await pumpHome(tester,
          scope: const BranchScope(allowedBranchIds: {2}, primaryBranchId: 2),
          branches: all);
      await tester.tap(key('home_branch_dropdown'));
      await tester.pumpAndSettle();
      expect(find.text('فرع الجنوب', skipOffstage: false), findsWidgets);
      expect(find.text('فرع الشمال', skipOffstage: false), findsNothing);
      expect(find.text('فرع الشرق', skipOffstage: false), findsNothing);
    });

    testWidgets('صلاحيةٌ كاملة ⇒ كلُّ الفروع', (tester) async {
      await pumpHome(tester, branches: all);
      await tester.tap(key('home_branch_dropdown'));
      await tester.pumpAndSettle();
      for (final n in ['فرع الشمال', 'فرع الجنوب', 'فرع الشرق']) {
        expect(find.text(n, skipOffstage: false), findsWidgets, reason: n);
      }
    });
  });

  group('التنبيهات خلف بوّاباتها', () {
    testWidgets('لا شيء ⇒ «لا توجد تنبيهات»', (tester) async {
      await pumpHome(tester);
      expect(find.text('لا توجد تنبيهات'), findsOneWidget);
    });

    testWidgets('بالأكواد والشاشات: الصفوفُ الأربعةُ ظاهرة', (tester) async {
      await pumpHome(tester,
          perms: [
            PermissionCodes.dashboardAlerts,
            PermissionCodes.dashboardFinanceView,
          ],
          allowed: [0, 8, 11, 47],
          lowStock: 3,
          approvals: 2,
          unread: 4);
      expect(key('home_alert_low_stock'), findsOneWidget);
      expect(key('home_alert_approvals'), findsOneWidget);
      expect(key('home_alert_overdue'), findsOneWidget);
      expect(key('home_alert_notifications'), findsOneWidget);
      expect(find.text('لا توجد تنبيهات'), findsNothing);
    });

    testWidgets('بلا dashboard_alerts ولا شاشة الموافقات ولا كودٍ مالي ⇒ تُحذف',
        (tester) async {
      await pumpHome(tester, lowStock: 3, approvals: 2);
      expect(key('home_alert_low_stock'), findsNothing);
      expect(key('home_alert_approvals'), findsNothing);
      expect(key('home_alert_overdue'), findsNothing);
      expect(find.text('لا توجد تنبيهات'), findsOneWidget);
    });
  });
}
