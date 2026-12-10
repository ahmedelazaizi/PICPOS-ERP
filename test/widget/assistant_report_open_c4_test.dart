// دفعة ج4: زرُّ المساعد يفتح تقرير الضريبة وأعمار الذمم وسجلَّ العمليات وعارضَ
// التقرير (تحليل سلوك العملاء) على الفترة المكتوبة. المسارُ الحقيقيُّ كلُّه:
// لوحةُ المساعد + المحرّكُ الحقيقيّ + `AppShell` + الوجهةُ الحقيقيّة، **والتابُ
// مبنيٌّ في الخلف** (درسُ DEFECT-312: الطلبُ بعد انتهاء إطار التنقّل وإلا مسحه
// `popUntil`). الشاشةُ تُعرَف بنوع الودجت وحقولِه وبما وصل مستودعَها.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/reports_hub_kpi_provider.dart';
import 'package:picpos_erp/domain/repositories/activity_log_repository.dart';
import 'package:picpos_erp/domain/repositories/branch_repository.dart';
import 'package:picpos_erp/presentation/activity_log_picpos/screens/activity_log_picpos_screen.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/providers/pending_screen_prefill.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/ar_aging_report_picpos_screen.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/report_definitions_picpos.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/report_view_picpos_screen.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/tax_report_picpos_screen.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:picpos_erp/services/assistant/assistant_kb_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _reportsIdx = ScreenId.reports.navigationIndex;
final _logIdx = ScreenId.activityLog.navigationIndex;
final _settingsIdx = ScreenId.settings.navigationIndex;

const _kpi = ReportsHubKpi(
  revenue: (today: 0, yesterday: 0),
  netProfit: (today: 0, yesterday: 0),
  invoices: (today: 0, yesterday: 0),
  salesReturns: (today: 0, yesterday: 0),
);

class _TestCfdController extends CfdController {
  @override
  void build() {}
}

class _TestThemeModeNotifier extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.light;
}

class _FixedAuth extends AuthNotifier {
  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
        id: 1, name: 'محاسب', isSystemRole: false, createdAt: now, rowVersion: 1);
    final user = User(
      id: 7,
      username: 'u7',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'u7',
      roleId: role.id,
      defaultScreen: '0',
      isLocked: false,
      isActive: true,
      discountLimitIsPercent: true,
      forcePasswordChange: false,
      createdAt: now,
      rowVersion: 1,
    );
    return AuthState(
      userWithRole: UserWithRole(user: user, role: role),
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
    );
  }
}

class _L extends UserLocaleNotifier {
  @override
  Locale build() => const Locale('ar');
}

class _Log implements IActivityLogRepository {
  final calls = <(DateTime?, DateTime?)>[];

  @override
  Future<List<dynamic>> getActivityLogs({
    int limit = 100,
    int offset = 0,
    DateTime? fromDate,
    DateTime? toDate,
    int? userId,
    String? action,
    String? entityType,
    int? branchId,
  }) async {
    calls.add((fromDate, toDate));
    return const [];
  }

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Branches implements IBranchRepository {
  @override
  Future<List<Branche>> getBranches() async => const [];

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// يحاكي هيكلَ التطبيق: الشاشاتُ في `IndexedStack` داخل `AppShell`. التقاريرُ
/// وسجلُّ العمليات مبنيّان في الخلف منذ البداية عند [background].
class _Host extends StatefulWidget {
  const _Host({required this.background, required this.nav});
  final bool background;
  final List<int> nav;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int _index = _settingsIdx;
  late final Set<int> _opened = {
    _settingsIdx,
    if (widget.background) ...[_reportsIdx, _logIdx],
  };

  @override
  Widget build(BuildContext context) {
    final order = _opened.toList();
    return AppShell(
      currentIndex: _index,
      onNavigate: (i) {
        widget.nav.add(i);
        setState(() {
          _opened.add(i);
          _index = i;
        });
      },
      tabs: [
        for (final i in order)
          ScreenTabView(index: i, label: 't$i', icon: PhosphorIconsBold.gear),
      ],
      onSelectTab: (_) {},
      onCloseTab: (_) {},
      child: IndexedStack(
        index: order.indexOf(_index).clamp(0, order.length - 1),
        children: [
          for (final i in order)
            KeyedSubtree(
              key: ValueKey<int>(i),
              child: i == _reportsIdx
                  ? const Scaffold(body: ReportsPicposScreen())
                  : i == _logIdx
                      ? const Scaffold(body: ActivityLogPicposScreen())
                      : const SizedBox.expand(),
            ),
        ],
      ),
    );
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> _pump(
  WidgetTester tester, {
  required bool background,
  required List<String> permissions,
  required List<int> nav,
  required _Log log,
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(2400, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final previous = FlutterError.onError;
  FlutterError.onError = (d) {
    if (d.exceptionAsString().contains('A RenderFlex overflowed')) return;
    previous?.call(d);
  };
  addTearDown(() => FlutterError.onError = previous);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        assistantPackageScreensProvider.overrideWithValue(
            {ScreenId.reports, ScreenId.settings, ScreenId.activityLog}),
        userLocaleProvider.overrideWith(_L.new),
        cfdControllerProvider.overrideWith(_TestCfdController.new),
        authProvider.overrideWith(_FixedAuth.new),
        userNavItemsProvider.overrideWith((ref) async => const <NavItemDef>[]),
        currentUserPermissionsProvider.overrideWith((ref) async => permissions),
        userRoleProvider.overrideWith((ref) async => null),
        showTopBarProvider.overrideWith((ref) async => true),
        userAllowedScreensProvider
            .overrideWith((ref) async => [_reportsIdx, _settingsIdx, _logIdx]),
        themeModeProvider.overrideWith(_TestThemeModeNotifier.new),
        reportsHubKpiProvider.overrideWith((ref) async => _kpi),
        activityLogRepositoryProvider.overrideWithValue(log),
        branchRepositoryProvider.overrideWithValue(_Branches()),
        allUsersProvider.overrideWith((ref) => Stream.value(const [])),
        allBranchesProvider.overrideWith((ref) => Stream.value(const [])),
        assistantSettingsProvider
            .overrideWith((ref) async => AssistantSettings.defaults),
        assistantKbEngineBuilderProvider
            .overrideWithValue((text) async => buildKbEngine(text)),
        assistantKbSourceProvider.overrideWithValue(
            () async => File('assets/assistant/kb.json').readAsStringSync()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [defaultUserLocale, englishUserLocale],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: _Host(background: background, nav: nav),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _ask(WidgetTester tester, String q) async {
  final entry = find.byKey(const Key('assistant_entry_button'));
  if (entry.evaluate().isNotEmpty) {
    await tester.tap(entry);
    await _settle(tester);
  }
  await tester.enterText(find.byKey(const Key('assistant_input')), q);
  await tester.tap(find.byKey(const Key('assistant_send_btn')));
  await _settle(tester);
}

Future<void> _askAndOpen(WidgetTester tester, String q) async {
  await _ask(tester, q);
  final all = find.byKey(const Key('assistant_open_screen_btn'));
  expect(all, findsWidgets, reason: 'الجوابُ بلا زرّ: $q');
  final btn = all.last;
  await tester.ensureVisible(btn);
  await tester.tap(btn);
  await _settle(tester);
}

const _perms = [
  PermissionCodes.reportsView,
  PermissionCodes.reportsTaxes,
  PermissionCodes.auditView,
];

const _qTax = 'تقرير الضريبة من 1/1/2026 إلى 31/1/2026';
const _qAging = 'أعمار الذمم حتى 31/3/2026';
const _qAgingNone = 'أعمار الذمم';
const _qLog = 'سجل العمليات من 1/3/2026 لحد 10/3/2026';
const _qBehavior = 'تحليل سلوك العملاء من 1/2/2026 إلى 28/2/2026';

void _t(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    pendingPicposReport.clear();
    pendingScreenPrefill.clear();
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }, timeout: const Timeout(Duration(minutes: 3)));
}

void main() {
  for (final bg in [false, true]) {
    final where = bg ? 'التقاريرُ والسجلُّ في تابٍ خلفيّ' : 'غيرُ مبنيّة';

    _t('🔴 الضريبة ($where) ⇒ شاشةُ الضريبة بالفترة لا مركزُ التقارير', (tester) async {
      final nav = <int>[];
      await _pump(tester,
          background: bg, permissions: _perms, nav: nav, log: _Log());
      await _askAndOpen(tester, _qTax);
      expect(nav, [_reportsIdx]);
      final s = tester.widget<TaxReportPicposScreen>(find.byType(TaxReportPicposScreen));
      expect(s.prefill!.range!.start, DateTime(2026, 1, 1));
      expect(s.prefill!.range!.end, DateTime(2026, 1, 31, 23, 59, 59));
      expect(find.text('2026/01/01 → 2026/01/31'), findsOneWidget);
    });

    _t('🔴 أعمار الذمم ($where) ⇒ الشاشةُ بتاريخ «حتى»', (tester) async {
      await _pump(tester,
          background: bg, permissions: _perms, nav: <int>[], log: _Log());
      await _askAndOpen(tester, _qAging);
      final s = tester.widget<ArAgingReportPicposScreen>(
          find.byType(ArAgingReportPicposScreen));
      expect(s.prefill!.asOf, DateTime(2026, 3, 31, 23, 59, 59));
      expect(s.prefill!.range, isNull);
      expect(find.text('بتاريخ 2026-03-31'), findsWidgets);
    });

    _t('🔴 أعمار الذمم بلا تاريخ ($where) ⇒ الشاشةُ على اليوم كما كانت', (tester) async {
      await _pump(tester,
          background: bg, permissions: _perms, nav: <int>[], log: _Log());
      await _askAndOpen(tester, _qAgingNone);
      final s = tester.widget<ArAgingReportPicposScreen>(
          find.byType(ArAgingReportPicposScreen));
      expect(s.prefill?.asOf, isNull);
      final today = DateTime.now();
      final label = 'بتاريخ ${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
      expect(find.text(label), findsWidgets);
    });

    _t('🔴 سجلُّ العمليات ($where) ⇒ يصل مستودعَه المدى المكتوب', (tester) async {
      final log = _Log();
      final nav = <int>[];
      await _pump(tester, background: bg, permissions: _perms, nav: nav, log: log);
      await _askAndOpen(tester, _qLog);
      expect(nav, [_logIdx]);
      expect(find.byType(ActivityLogPicposScreen), findsOneWidget);
      final (from, to) = log.calls.last;
      expect(from, DateTime(2026, 3, 1));
      expect(to, DateTime(2026, 3, 10, 23, 59, 59, 999));
    });

    _t('🔴 عارضُ التقرير: تحليل سلوك العملاء ($where) ⇒ بالفترة', (tester) async {
      await _pump(tester,
          background: bg, permissions: _perms, nav: <int>[], log: _Log());
      await _askAndOpen(tester, _qBehavior);
      final s = tester.widget<ReportViewPicposScreen>(find.byType(ReportViewPicposScreen));
      expect(s.definition.title, partyBehaviorReport(suppliers: false).title);
      expect(s.prefill!.range!.start, DateTime(2026, 2, 1));
      expect(s.prefill!.range!.end, DateTime(2026, 2, 28, 23, 59, 59));
      expect(find.text('2026/02/01 ← 2026/02/28'), findsOneWidget);
    });
  }

  _t('🔴 صلاحيةٌ مشروطة (cond:) ⇒ لا زرَّ ولا تنقّلَ ولا طلبَ (الضريبة)', (tester) async {
    final nav = <int>[];
    await _pump(tester,
        background: true,
        permissions: [..._perms, 'cond:${PermissionCodes.reportsTaxes}'],
        nav: nav,
        log: _Log());
    await _ask(tester, _qTax);
    expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
    expect(find.byKey(const Key('assistant_action_blocked')), findsOneWidget);
    expect(nav, isEmpty);
    expect(pendingPicposReport.take(), isNull);
  });

  _t('🔴 صلاحيةٌ مشروطة (cond:) ⇒ لا زرَّ ولا طلبَ (سجلُّ العمليات)', (tester) async {
    final nav = <int>[];
    final log = _Log();
    await _pump(tester,
        background: true,
        permissions: [..._perms, 'cond:${PermissionCodes.auditView}'],
        nav: nav,
        log: log);
    final before = log.calls.length;
    await _ask(tester, _qLog);
    expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
    expect(find.byKey(const Key('assistant_action_blocked')), findsOneWidget);
    expect(nav, isEmpty);
    expect(pendingScreenPrefill.take(ScreenId.activityLog), isNull);
    expect(log.calls.length, before);
  });

  _t('🔴 صلاحيةٌ ناقصة ⇒ لا زرَّ (الضريبة بلا «تقرير الضرائب»)', (tester) async {
    final nav = <int>[];
    await _pump(tester,
        background: true,
        permissions: const [PermissionCodes.reportsView, PermissionCodes.auditView],
        nav: nav,
        log: _Log());
    await _ask(tester, _qTax);
    expect(pendingPicposReport.take(), isNull);
    expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
    expect(nav, isEmpty);
  });

  _t('الرقائقُ والزرُّ بنسبة خطّ 1.3 وRTL (سجلُّ العمليات)', (tester) async {
    await _pump(tester,
        background: true, permissions: _perms, nav: <int>[], log: _Log(), scale: 1.3);
    await _ask(tester, _qLog);
    expect(tester.takeException(), isNull);
    final chips = find.byKey(const Key('assistant_action_chips'));
    expect(chips, findsOneWidget);
    expect(Directionality.of(tester.element(chips)), TextDirection.rtl);
    expect(find.text('الفترة: 1/3/2026 — 10/3/2026'), findsOneWidget);
    final btn = find.byKey(const Key('assistant_open_screen_btn'));
    expect(find.descendant(of: btn, matching: find.text('افتح سجل العمليات: 1/3/2026 — 10/3/2026')),
        findsOneWidget);
  });

  _t('الرقائقُ والزرُّ بنسبة خطّ 1.3 وRTL (أعمار الذمم «حتى»)', (tester) async {
    await _pump(tester,
        background: true, permissions: _perms, nav: <int>[], log: _Log(), scale: 1.3);
    await _ask(tester, _qAging);
    expect(tester.takeException(), isNull);
    expect(find.text('الفترة: حتى 31/3/2026'), findsOneWidget);
    expect(Directionality.of(tester.element(find.byKey(const Key('assistant_action_chips')))),
        TextDirection.rtl);
  });
}
