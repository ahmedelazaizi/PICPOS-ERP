// «افتح ميزان المراجعة / القوائم المالية / دفتر الأستاذ» من المساعد في الهيكل
// (ج2 + ج3): الزرُّ والرقائقُ بالفترة والحساب، «تنقّل ثم طلب» عبر
// `pendingScreenPrefill`، وشرطُ صلاحية الشاشة **بلا موافقة مدير**.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/providers/pending_picpos_report.dart';
import 'package:picpos_erp/presentation/providers/pending_screen_prefill.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:picpos_erp/services/assistant/assistant_kb_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
        userLocaleProvider.overrideWith(() => _L(const Locale('ar'))),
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

const _tb = ScreenId.trialBalance;
const _fs = ScreenId.financialStatements;
const _gl = ScreenId.generalLedger;
const _reports = [PermissionCodes.reportsView];

/// المساعدُ نفسُه يشترط reports_view (assistant_state.dart)، ثم الدفترُ settings_view.
const _ledger = [PermissionCodes.reportsView, PermissionCodes.settingsView];
final _btn = find.byKey(const Key('assistant_open_screen_btn'));

Future<List<String>> _open(
  WidgetTester tester,
  String question, {
  required List<String> permissions,
  required ScreenId target,
}) async {
  final events = <String>[];
  void onReq() => events.add('request');
  pendingScreenPrefill.addListener(onReq);
  addTearDown(() => pendingScreenPrefill.removeListener(onReq));
  await _pump(
    tester,
    permissions: permissions,
    allowed: [target.navigationIndex],
    package: {target},
    onNavigate: (i) => events.add('nav:$i'),
  );
  await _ask(tester, question);
  await tester.ensureVisible(_btn);
  await tester.tap(_btn);
  await _settle(tester);
  return events;
}

void main() {
  // العناصرُ المحاسبيّة هنا من «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  EffectiveEdition.debugOverride = 'full';
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  setUp(() {
    pendingScreenPrefill.clear();
    pendingPicposReport.clear();
  });

  _t('🔴 ميزان المراجعة: الزرُّ والرقائقُ، والنقرُ: تنقّل ثم طلبٌ بالفترة',
      (tester) async {
    final events = await _open(tester,
        'ميزان المراجعة من 1/1/2026 إلى 31/3/2026',
        permissions: _reports, target: _tb);
    expect(find.text('الفترة: 1/1/2026 — 31/3/2026'), findsOneWidget);
    expect(
        find.descendant(
            of: _btn,
            matching: find.text('افتح ميزان المراجعة: 1/1/2026 — 31/3/2026')),
        findsOneWidget);
    expect(events, ['nav:${_tb.navigationIndex}', 'request'],
        reason: 'الطلبُ قبل التنقّل كان يُمسَح بـpopUntil قبل أن يُرى');
    final p = pendingScreenPrefill.take(_tb)!;
    expect(p.range!.start, DateTime(2026, 1, 1));
    expect(p.range!.end, DateTime(2026, 3, 31, 23, 59, 59));
    expect(p.tab, isNull);
    expect(pendingPicposReport.take(), isNull, reason: 'ليس نوع (ب)');
    expect(
        find.text('فُتح ميزان المراجعة · الفترة: 1/1/2026 — 31/3/2026'),
        findsOneWidget);
  });

  _t('🔴 قائمة الدخل: التبويبُ والفترةُ إلى القوائم المالية', (tester) async {
    final events = await _open(tester,
        'قائمة الدخل من 1/1/2026 إلى 31/3/2026',
        permissions: _reports, target: _fs);
    expect(events, ['nav:${_fs.navigationIndex}', 'request']);
    final p = pendingScreenPrefill.take(_fs)!;
    expect(p.tab, 'incomeStatement');
    expect(p.range!.start, DateTime(2026, 1, 1));
    expect(p.range!.end, DateTime(2026, 3, 31, 23, 59, 59));
    expect(pendingScreenPrefill.take(_tb), isNull);
  });

  _t('🔴 الميزانية: تاريخٌ واحدٌ (asOf) لا مدى، ورقاقةُ «حتى»', (tester) async {
    final events = await _open(
        tester, 'الميزانية العمومية حتى 31/12/2025',
        permissions: _reports, target: _fs);
    expect(find.text('الفترة: حتى 31/12/2025'), findsOneWidget);
    expect(events, ['nav:${_fs.navigationIndex}', 'request']);
    final p = pendingScreenPrefill.take(_fs)!;
    expect(p.tab, 'balanceSheet');
    expect(p.range, isNull);
    expect(p.asOf, DateTime(2025, 12, 31, 23, 59, 59));
  });

  _t('🔴 التدفقات النقدية: التبويبُ cashFlows', (tester) async {
    await _open(tester, 'التدفقات النقدية من 1/1/2026 إلى 31/3/2026',
        permissions: _reports, target: _fs);
    final p = pendingScreenPrefill.take(_fs)!;
    expect(p.tab, 'cashFlows');
    expect(p.range!.end, DateTime(2026, 3, 31, 23, 59, 59));
  });

  _t('🔴 دفتر الأستاذ: الحسابُ بنصّه الخام والفترة', (tester) async {
    final events = await _open(tester,
        'كشف حساب البنك الأهلي من 1/1/2026 إلى 31/1/2026',
        permissions: _ledger, target: _gl);
    expect(find.text('الحساب: البنك الأهلي'), findsOneWidget);
    expect(find.text('الفترة: 1/1/2026 — 31/1/2026'), findsOneWidget);
    expect(events, ['nav:${_gl.navigationIndex}', 'request']);
    final p = pendingScreenPrefill.take(_gl)!;
    expect(p.accountQuery, 'البنك الأهلي');
    expect(p.partyQuery, isNull);
    expect(p.range!.start, DateTime(2026, 1, 1));
    expect(p.range!.end, DateTime(2026, 1, 31, 23, 59, 59));
  });

  _t('🔴 صلاحيةُ الشاشة مشروطة (cond:) ⇒ لا زرَّ ولا طلبَ، ونصٌّ صريح',
      (tester) async {
    final nav = <int>[];
    await _pump(
      tester,
      permissions: ['cond:${PermissionCodes.reportsView}', ..._reports],
      allowed: [_tb.navigationIndex],
      package: {_tb},
      onNavigate: nav.add,
    );
    await _ask(tester, 'ميزان المراجعة من 1/1/2026 إلى 31/3/2026');
    expect(_btn, findsNothing);
    expect(find.byKey(const Key('assistant_action_blocked')), findsOneWidget);
    expect(find.textContaining('— يمنحها مدير النظام.'), findsOneWidget);
    expect(nav, isEmpty);
    expect(pendingScreenPrefill.take(_tb), isNull);
  });

  _t('🔴 دفترُ الأستاذ بلا settings_view ⇒ لا زرَّ ولا طلب', (tester) async {
    final nav = <int>[];
    await _pump(
      tester,
      permissions: _reports,
      allowed: [_gl.navigationIndex],
      package: {_gl},
      onNavigate: nav.add,
    );
    await _ask(tester, 'كشف حساب البنك الأهلي من 1/1/2026 إلى 31/1/2026');
    expect(_btn, findsNothing);
    expect(nav, isEmpty);
    expect(pendingScreenPrefill.take(_gl), isNull);
  });

  _t('🔴 الشاشةُ خارجَ ما يفتحه المستخدم ⇒ لا رقائق ولا تنقّل', (tester) async {
    final nav = <int>[];
    await _pump(
      tester,
      permissions: _reports,
      allowed: [ScreenId.fiscalYear.navigationIndex],
      package: {ScreenId.fiscalYear},
      onNavigate: nav.add,
    );
    await _ask(tester, 'ميزان المراجعة من 1/1/2026 إلى 31/3/2026');
    expect(find.byKey(const Key('assistant_action_chips')), findsNothing);
    expect(nav, isEmpty);
    expect(pendingScreenPrefill.take(_tb), isNull);
  });

  _t('نسبةُ خطّ 1.3 وRTL: رقائقُ الحساب والفترة تلتفّ بلا فيضان', (tester) async {
    await _pump(
      tester,
      permissions: _ledger,
      allowed: [_gl.navigationIndex],
      package: {_gl},
      onNavigate: (_) {},
      textScale: 1.3,
    );
    await _ask(tester, 'كشف حساب البنك الأهلي من 1/1/2026 إلى 31/1/2026');
    expect(tester.takeException(), isNull);
    final chips = find.byKey(const Key('assistant_action_chips'));
    expect(chips, findsOneWidget);
    expect(Directionality.of(tester.element(chips)), TextDirection.rtl);
  });
}
