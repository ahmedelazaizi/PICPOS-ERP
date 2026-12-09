// «افتح كشف حساب …» من المساعد في الهيكل (ب2): السياقُ للمحرك، الزرُّ والرقائق،
// الترتيبُ «تنقّل ثم طلب»، وشرطُ صلاحية المدخل **بلا موافقة مدير**.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_assistant/picpos_assistant.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:picpos_erp/services/assistant/assistant_kb_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _question = 'كشف حساب عميل نقدي من بداية 1/10/2026 الى 9/12/2026';
final _reportsIdx = ScreenId.reports.navigationIndex;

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
      rowVersion: 1,
    );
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
  _L(this.l);
  final Locale l;
  @override
  Locale build() {
    I18nCatalog.setLocale(l);
    return l;
  }
}

/// محرّكٌ يلتقط السياق ويرجع بلا جواب.
class _CaptureEngine implements AssistantEngine {
  AssistantContext? seen;
  @override
  Future<AssistantAnswer> ask(String question, AssistantContext context) async {
    seen = context;
    return const AssistantAnswer.unknown();
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> _pump(
  WidgetTester tester, {
  required List<String> permissions,
  required List<int> allowed,
  required Set<ScreenId> package,
  required void Function(int) onNavigate,
  AssistantEngine? engine,
  Locale locale = const Locale('ar'),
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        assistantPackageScreensProvider.overrideWithValue(package),
        userLocaleProvider.overrideWith(() => _L(locale)),
        cfdControllerProvider.overrideWith(_TestCfdController.new),
        authProvider.overrideWith(_FixedAuth.new),
        userNavItemsProvider.overrideWith((ref) async => const <NavItemDef>[]),
        currentUserPermissionsProvider.overrideWith((ref) async => permissions),
        userRoleProvider.overrideWith((ref) async => null),
        showTopBarProvider.overrideWith((ref) async => true),
        userAllowedScreensProvider.overrideWith((ref) async => allowed),
        themeModeProvider.overrideWith(_TestThemeModeNotifier.new),
        assistantSettingsProvider
            .overrideWith((ref) async => AssistantSettings.defaults),
        assistantKbEngineBuilderProvider
            .overrideWithValue((text) async => buildKbEngine(text)),
        assistantKbSourceProvider.overrideWithValue(
            () async => File('assets/assistant/kb.json').readAsStringSync()),
        if (engine != null) assistantEngineProvider.overrideWithValue(engine),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: locale,
        supportedLocales: const [defaultUserLocale, englishUserLocale],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AppShell(
          currentIndex: ScreenId.settings.navigationIndex,
          onNavigate: onNavigate,
          tabs: [
            ScreenTabView(
              index: ScreenId.settings.navigationIndex,
              label: 'الإعدادات',
              icon: PhosphorIconsBold.gear,
            ),
          ],
          onSelectTab: (_) {},
          onCloseTab: (_) {},
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _ask(WidgetTester tester, String q) async {
  await tester.tap(find.byKey(const Key('assistant_entry_button')));
  await _settle(tester);
  await tester.enterText(find.byKey(const Key('assistant_input')), q);
  await tester.tap(find.byKey(const Key('assistant_send_btn')));
  await _settle(tester);
}

void _t(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }, timeout: const Timeout(Duration(minutes: 2)));
}

const _perms = [PermissionCodes.reportsView, PermissionCodes.customersView];

void main() {
  setUp(pendingPicposReport.clear);

  _t('🔴 السياقُ للمحرّك: ساعةُ الجهاز وأسماءُ الشاشات المسموحة', (tester) async {
    final engine = _CaptureEngine();
    await _pump(
      tester,
      permissions: _perms,
      allowed: [_reportsIdx, ScreenId.customers.navigationIndex, 99999],
      package: {ScreenId.reports, ScreenId.customers},
      onNavigate: (_) {},
      engine: engine,
    );
    final before = DateTime.now();
    await _ask(tester, 'مرحبا');
    final c = engine.seen!;
    expect(c.now, isNotNull);
    expect(c.now!.difference(before).inSeconds.abs(), lessThan(30));
    expect(c.availableScreenRefs, {'reports', 'customers'},
        reason: 'فهرسٌ مجهولٌ يُتجاهَل، والباقي بأسماء ScreenId');
  });

  _t('🔴 الزرُّ يحمل action.label والرقائقُ بالتواريخ والطرف؛ والنقرُ: تنقّل ثم طلب',
      (tester) async {
    final events = <String>[];
    void onReq() => events.add('request');
    pendingPicposReport.addListener(onReq);
    addTearDown(() => pendingPicposReport.removeListener(onReq));
    await _pump(
      tester,
      permissions: _perms,
      allowed: [_reportsIdx],
      package: {ScreenId.reports},
      onNavigate: (i) => events.add('nav:$i'),
    );
    await _ask(tester, _question);
    expect(find.text('الفترة: 1/10/2026 — 9/12/2026'), findsOneWidget);
    expect(find.text('العميل: عميل نقدي'), findsOneWidget);
    final btn = find.byKey(const Key('assistant_open_screen_btn'));
    expect(btn, findsOneWidget);
    expect(find.descendant(of: btn, matching: find.text('افتح الشاشة')),
        findsNothing);
    expect(
        find.descendant(
            of: btn,
            matching: find.text('افتح كشف حساب العميل: 1/10/2026 — 9/12/2026')),
        findsOneWidget);

    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await _settle(tester);

    expect(events, ['nav:$_reportsIdx', 'request'],
        reason: 'الطلبُ قبل التنقّل كان يُمسَح بـpopUntil قبل أن يُرى');
    final req = pendingPicposReport.take()!;
    expect(req.categoryId, 'customers');
    expect(req.reportId, 'cust_statement');
    expect(req.prefill!.partyQuery, 'عميل نقدي');
    expect(req.prefill!.partyKind, 'customer');
    expect(req.prefill!.range!.start, DateTime(2026, 10, 1));
    expect(req.prefill!.range!.end, DateTime(2026, 12, 9, 23, 59, 59));
    expect(
        find.text('فُتح كشف حساب العميل · الفترة: 1/10/2026 — 9/12/2026 · '
            'العميل: عميل نقدي'),
        findsOneWidget);
  });

  _t('🔴 صلاحيةُ المدخل مشروطة (cond:) ⇒ لا زرَّ ولا طلبَ، ونصٌّ صريح',
      (tester) async {
    final nav = <int>[];
    await _pump(
      tester,
      permissions: [..._perms, 'cond:${PermissionCodes.customersView}'],
      allowed: [_reportsIdx],
      package: {ScreenId.reports},
      onNavigate: nav.add,
    );
    await _ask(tester, _question);
    expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
    expect(find.byKey(const Key('assistant_action_blocked')), findsOneWidget);
    expect(find.textContaining('— يمنحها مدير النظام.'), findsOneWidget);
    expect(nav, isEmpty);
    expect(pendingPicposReport.take(), isNull);
  });

  _t('🔴 الوجهةُ خارجَ ما يفتحه المستخدمُ ⇒ لا إجراءَ ولا رقائق ولا تنقّل',
      (tester) async {
    final nav = <int>[];
    await _pump(
      tester,
      permissions: _perms,
      allowed: [ScreenId.fiscalYear.navigationIndex],
      package: {ScreenId.fiscalYear},
      onNavigate: nav.add,
    );
    await _ask(tester, _question);
    expect(find.byKey(const Key('assistant_action_chips')), findsNothing);
    expect(nav, isEmpty);
    expect(pendingPicposReport.take(), isNull);
  });

  _t('نسبةُ خطّ 1.3 وRTL: الرقائقُ تلتفّ بلا فيضان', (tester) async {
    await _pump(
      tester,
      permissions: _perms,
      allowed: [_reportsIdx],
      package: {ScreenId.reports},
      onNavigate: (_) {},
      textScale: 1.3,
    );
    await _ask(tester, _question);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('assistant_action_chips')), findsOneWidget);
    expect(Directionality.of(tester.element(find.byKey(const Key('assistant_action_chips')))),
        TextDirection.rtl);
  });
}
