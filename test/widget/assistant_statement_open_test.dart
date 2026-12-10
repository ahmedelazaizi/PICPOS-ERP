// DEFECT-312: زرُّ المساعد لكشف حساب المورد (وللعميل بلا طرف) كان يترك المستخدم
// في «مركز التقارير». الاختبارُ يمرّ بالمسار الحقيقيّ كلِّه: لوحةُ المساعد +
// المحرّكُ الحقيقيّ + `AppShell` + شاشةُ التقارير الحقيقيّة بكتالوجها، والتابُ
// المبنيُّ في الخلف كما في الجلسة الفعليّة (الاستعمالُ الثاني فصاعداً).
// الشاشةُ المقصودةُ تُعرَف بنوع الودجت `PartyStatementPicposScreen` وحقلِ
// `isSupplier` لا بنصٍّ.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/reports_hub_kpi_provider.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:picpos_erp/presentation/party_statement_picpos/screens/party_statement_picpos_screen.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/reports_picpos_screen.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:picpos_erp/services/assistant/assistant_kb_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _reportsIdx = ScreenId.reports.navigationIndex;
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
        id: 1,
        name: 'محاسب',
        isSystemRole: false,
        createdAt: now,
        rowVersion: 1);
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

/// يحاكي هيكلَ التطبيق: الشاشاتُ في `IndexedStack` داخل `AppShell`، والتنقّلُ
/// يغيّر `currentIndex`. [reportsInBackground] ⇒ شاشةُ التقارير مبنيّةٌ في تابٍ
/// خلفيّ منذ البداية.
class _Host extends StatefulWidget {
  const _Host({required this.reportsInBackground, required this.nav});
  final bool reportsInBackground;
  final List<int> nav;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int _index = _settingsIdx;
  late final Set<int> _opened = {
    _settingsIdx,
    if (widget.reportsInBackground) _reportsIdx,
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
          ScreenTabView(
              index: i, label: 't$i', icon: PhosphorIconsBold.gear),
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
  required bool reportsInBackground,
  required List<String> permissions,
  required List<int> nav,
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
        assistantPackageScreensProvider
            .overrideWithValue({ScreenId.reports, ScreenId.settings}),
        userLocaleProvider.overrideWith(_L.new),
        cfdControllerProvider.overrideWith(_TestCfdController.new),
        authProvider.overrideWith(_FixedAuth.new),
        userNavItemsProvider.overrideWith((ref) async => const <NavItemDef>[]),
        currentUserPermissionsProvider.overrideWith((ref) async => permissions),
        userRoleProvider.overrideWith((ref) async => null),
        showTopBarProvider.overrideWith((ref) async => true),
        userAllowedScreensProvider
            .overrideWith((ref) async => [_reportsIdx, _settingsIdx]),
        themeModeProvider.overrideWith(_TestThemeModeNotifier.new),
        reportsHubKpiProvider.overrideWith((ref) async => _kpi),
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
        home: _Host(reportsInBackground: reportsInBackground, nav: nav),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _askAndOpen(WidgetTester tester, String q) async {
  final entry = find.byKey(const Key('assistant_entry_button'));
  if (entry.evaluate().isNotEmpty) {
    await tester.tap(entry);
    await _settle(tester);
  }
  await tester.enterText(find.byKey(const Key('assistant_input')), q);
  await tester.tap(find.byKey(const Key('assistant_send_btn')));
  await _settle(tester);
  // الأحدثُ = زرُّ آخرِ جواب (الجوابُ السابقُ يبقى في المحادثة).
  final all = find.byKey(const Key('assistant_open_screen_btn'));
  expect(all, findsWidgets, reason: 'الجوابُ بلا زرّ: $q');
  final btn = all.last;
  await tester.ensureVisible(btn);
  await tester.tap(btn);
  await _settle(tester);
}

const _perms = [
  PermissionCodes.reportsView,
  PermissionCodes.customersView,
  PermissionCodes.reportsSuppliers,
];

const _qSupplier = 'كشف حساب المورد شركة النور من 1/1/2026 لحد 31/1/2026';
const _qCustomer = 'كشف حساب العميل أحمد من 1/10/2026 الى 9/12/2026';
const _qNoParty = 'كشف حساب نقدي من أول الشهر';

void _t(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    pendingPicposReport.clear();
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }, timeout: const Timeout(Duration(minutes: 3)));
}

PartyStatementPicposScreen _statement(WidgetTester tester) => tester
    .widget<PartyStatementPicposScreen>(find.byType(PartyStatementPicposScreen));

void main() {
  for (final bg in [false, true]) {
    final where = bg ? 'التقاريرُ في تابٍ خلفيّ' : 'التقاريرُ غيرُ مبنيّة';

    _t('🔴 المورد بطرف ($where) ⇒ شاشةُ كشف المورد لا مركزُ التقارير',
        (tester) async {
      final nav = <int>[];
      await _pump(tester,
          reportsInBackground: bg, permissions: _perms, nav: nav);
      await _askAndOpen(tester, _qSupplier);
      expect(nav, [_reportsIdx]);
      expect(find.byType(PartyStatementPicposScreen), findsOneWidget);
      final s = _statement(tester);
      expect(s.isSupplier, isTrue);
      expect(s.prefill!.partyQuery, 'شركة النور');
      expect(s.prefill!.range!.start, DateTime(2026, 1, 1));
      expect(s.prefill!.range!.end, DateTime(2026, 1, 31, 23, 59, 59));
    });

    _t('🔴 العميل بطرف ($where) ⇒ شاشةُ كشف العميل', (tester) async {
      await _pump(tester,
          reportsInBackground: bg, permissions: _perms, nav: <int>[]);
      await _askAndOpen(tester, _qCustomer);
      expect(find.byType(PartyStatementPicposScreen), findsOneWidget);
      final s = _statement(tester);
      expect(s.isSupplier, isFalse);
      expect(s.prefill!.partyQuery, 'أحمد');
    });

    _t('🔴 العميل بلا طرف ($where) ⇒ شاشةُ كشف العميل على المدى بلا طرف',
        (tester) async {
      await _pump(tester,
          reportsInBackground: bg, permissions: _perms, nav: <int>[]);
      await _askAndOpen(tester, _qNoParty);
      expect(find.byType(PartyStatementPicposScreen), findsOneWidget);
      final s = _statement(tester);
      expect(s.isSupplier, isFalse);
      expect(s.prefill!.partyQuery, isNull);
      expect(s.prefill!.range, isNotNull);
    });
  }

  _t('🔴 استعمالان متتاليان (عميل ثم مورد) والتقاريرُ مفتوحةٌ ⇒ الثاني يفتح كشفَ المورد',
      (tester) async {
    await _pump(tester,
        reportsInBackground: false, permissions: _perms, nav: <int>[]);
    await _askAndOpen(tester, _qCustomer);
    expect(_statement(tester).isSupplier, isFalse);
    await _askAndOpen(tester, _qSupplier);
    expect(find.byType(PartyStatementPicposScreen), findsOneWidget);
    expect(_statement(tester).isSupplier, isTrue);
  });
}
