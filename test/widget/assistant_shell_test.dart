// المساعد الذكي (د-4) في الهيكل:
//   (أ) زرُّ الهيكل يظهر لمدير النظام ولمن يملك `reports_view`، ويختفي للكاشير.
//   (ب) المفتاحُ الرئيسيّ مطفأٌ ⇒ يختفي الزرُّ للجميع بمن فيهم مدير النظام.
//   (ج) الزرُّ والاختصارُ Ctrl+Shift+A يفتحان اللوحةَ ويغلقانها.
//   (د) معرّفُ الشاشة النشطة يُنشَر (خ-1).
//   (هـ) لا أثرَ على المحتوى: بقاءُ حالةِ الشاشة عند تبدّل المفتاح وسطَ الجلسة.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/fiscal_permission_codes.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/assistant_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_permissions/picpos_permissions.dart';
import 'package:picpos_erp/presentation/assistant_picpos/assistant_state.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:picpos_erp/services/assistant/assistant_kb_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _btn = Key('assistant_entry_button');
const _panel = Key('assistant_panel');

class _TestCfdController extends CfdController {
  @override
  void build() {}
}

class _TestThemeModeNotifier extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.light;
}

class _FixedAuth extends AuthNotifier {
  _FixedAuth(this.roleName, this.isSystem);
  final String roleName;
  final bool isSystem;

  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
      id: 1,
      name: roleName,
      isSystemRole: isSystem,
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

class _ProbeState extends StatefulWidget {
  const _ProbeState();
  @override
  State<_ProbeState> createState() => _ProbeStateState();
}

class _ProbeStateState extends State<_ProbeState> {
  int taps = 0;
  @override
  Widget build(BuildContext context) => TextButton(
        key: const Key('probe'),
        onPressed: () => setState(() => taps++),
        child: Text('taps $taps'),
      );
}

Widget _app({
  required String roleName,
  required bool isSystem,
  required AssistantSettings settings,
  List<String> permissions = const [],
  int index = 12,
  Locale locale = const Locale('ar'),
  bool topBar = true,
  List<int>? allowed,
  Set<ScreenId>? package,
  void Function(int)? onNavigate,
}) {
  return ProviderScope(
    overrides: [
      if (package != null) assistantPackageScreensProvider.overrideWithValue(package),
      userLocaleProvider.overrideWith(() => _L(locale)),
      cfdControllerProvider.overrideWith(_TestCfdController.new),
      authProvider.overrideWith(() => _FixedAuth(roleName, isSystem)),
      userNavItemsProvider.overrideWith((ref) async => const <NavItemDef>[]),
      currentUserPermissionsProvider.overrideWith((ref) async => permissions),
      userRoleProvider.overrideWith((ref) async => null),
      showTopBarProvider.overrideWith((ref) async => topBar),
      if (allowed != null)
        userAllowedScreensProvider.overrideWith((ref) async => allowed),
      themeModeProvider.overrideWith(_TestThemeModeNotifier.new),
      assistantSettingsProvider.overrideWith((ref) async => settings),
      assistantKbEngineBuilderProvider.overrideWithValue((text) async => buildKbEngine(text)),
      assistantKbSourceProvider.overrideWithValue(
          () async => File('assets/assistant/kb.json').readAsStringSync()),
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
      home: AppShell(
        currentIndex: index,
        onNavigate: onNavigate ?? (_) {},
        tabs: [
          ScreenTabView(
            index: index,
            label: 'الإعدادات',
            icon: PhosphorIconsBold.gear,
          ),
        ],
        onSelectTab: (_) {},
        onCloseTab: (_) {},
        child: const _ProbeState(),
      ),
    ),
  );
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

Future<void> _pump(
  WidgetTester tester, {
  required String roleName,
  bool isSystem = false,
  AssistantSettings settings = AssistantSettings.defaults,
  List<String> permissions = const [],
  int index = 12,
  bool topBar = true,
  List<int>? allowed,
  Set<ScreenId>? package,
  void Function(int)? onNavigate,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(
    roleName: roleName,
    isSystem: isSystem,
    settings: settings,
    permissions: permissions,
    index: index,
    topBar: topBar,
    allowed: allowed,
    package: package,
    onNavigate: onNavigate,
  ));
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

void _t(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  }, timeout: const Timeout(Duration(minutes: 2)));
}

void main() {
  // بطاقةُ إقفال الشهر وتنبيهُ المحاسب من «الكاملة»؛ والافتراضيُّ هنا «لايت».
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  group('(أ) من يرى الزرّ', () {
    _t('🔴 مديرُ النظام يراه', (tester) async {
      await _pump(tester,
          roleName: 'مدير النظام',
          isSystem: true,
          permissions: const ['system_admin']);
      expect(find.byKey(_btn), findsOneWidget);
    });

    _t('🔴 المحاسبُ (reports_view) يراه', (tester) async {
      await _pump(tester,
          roleName: 'محاسب', permissions: const [PermissionCodes.reportsView]);
      expect(find.byKey(_btn), findsOneWidget);
    });

    _t('🔴 الكاشيرُ لا يراه ولا اختصارَ له', (tester) async {
      await _pump(tester, roleName: 'كاشير', permissions: const ['pos_access']);
      expect(find.byKey(_btn), findsNothing);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(find.byKey(_panel), findsNothing);
    });

    _t('🔴 اسمُ الدور وحدَه لا يكفي: «مدير النظام» غيرُ نظاميّ لا يراه',
        (tester) async {
      await _pump(tester, roleName: 'مدير النظام', isSystem: false);
      expect(find.byKey(_btn), findsNothing);
    });
  });

  group('(ب) المفتاحُ الرئيسيّ', () {
    _t('🔴 مطفأٌ ⇒ يختفي حتى لمدير النظام', (tester) async {
      await _pump(tester,
          roleName: 'مدير النظام',
          isSystem: true,
          permissions: const ['system_admin'],
          settings: AssistantSettings.defaults.copyWith(enabled: false));
      expect(find.byKey(_btn), findsNothing);
      expect(find.byKey(_panel), findsNothing);
    });

    _t('فشلُ القراءة (off) ⇒ مطفأ', (tester) async {
      await _pump(tester,
          roleName: 'مدير النظام',
          isSystem: true,
          permissions: const ['system_admin'],
          settings: AssistantSettings.off);
      expect(find.byKey(_btn), findsNothing);
    });
  });

  group('(ج) فتحُ اللوحة', () {
    _t('الزرُّ يفتح اللوحةَ ويغلقها', (tester) async {
      await _pump(tester,
          roleName: 'محاسب', permissions: const [PermissionCodes.reportsView]);
      expect(find.byKey(_panel), findsNothing);
      await tester.tap(find.byKey(_btn));
      await _settle(tester);
      expect(find.byKey(_panel), findsOneWidget);
      await tester.tap(find.byKey(const Key('assistant_close_btn')));
      await _settle(tester);
      expect(find.byKey(_panel), findsNothing);
    });

    _t('الاختصارُ Ctrl+Shift+A يبدّل اللوحة', (tester) async {
      await _pump(tester,
          roleName: 'محاسب', permissions: const [PermissionCodes.reportsView]);
      // تركيزٌ داخلَ الهيكل كما يحدث بنقرةٍ على المحتوى.
      await tester.tap(find.byKey(const Key('probe')));
      await tester.pump();
      Future<void> chord() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await _settle(tester);
      }

      await chord();
      expect(find.byKey(_panel), findsOneWidget);
      await chord();
      expect(find.byKey(_panel), findsNothing);
    });
  });

  group('(د) معرّفُ الشاشة النشطة', () {
    _t('يُنشَر اسمُ ScreenId للفهرس النشط', (tester) async {
      await _pump(tester,
          roleName: 'محاسب',
          permissions: const [PermissionCodes.reportsView],
          index: AppScreen.settings.value);
      final c = ProviderScope.containerOf(tester.element(find.byKey(_btn)));
      expect(c.read(activeScreenIdProvider), 'settings');
    });
  });

  group('(هـ) لا أثرَ على المحتوى', () {
    _t('🔴 المحتوى يبقى بحالته عند فتح اللوحة وإغلاقها', (tester) async {
      await _pump(tester,
          roleName: 'محاسب', permissions: const [PermissionCodes.reportsView]);
      await tester.tap(find.byKey(const Key('probe')));
      await tester.pump();
      expect(find.text('taps 1'), findsOneWidget);
      await tester.tap(find.byKey(_btn));
      await _settle(tester);
      expect(find.text('taps 1'), findsOneWidget,
          reason: 'فتحُ اللوحة لا يهدم حالةَ الشاشة');
      await tester.tap(find.byKey(const Key('assistant_close_btn')));
      await _settle(tester);
      expect(find.text('taps 1'), findsOneWidget);
    });

    _t('🔴 المحتوى يبقى بحالته للكاشير (لا حاضنةَ ظاهرة)', (tester) async {
      await _pump(tester, roleName: 'كاشير', permissions: const ['pos_access']);
      await tester.tap(find.byKey(const Key('probe')));
      await tester.pump();
      expect(find.text('taps 1'), findsOneWidget);
      expect(find.byKey(_panel), findsNothing);
    });
  });

  group('(ح) و(ط) المدخل 48×48 ويظهر والشريط العلويّ مخفيّ', () {
    _t('🔴 هدفُ اللمس ≥ 48×48', (tester) async {
      await _pump(tester,
          roleName: 'محاسب', permissions: const [PermissionCodes.reportsView]);
      final s = tester.getSize(find.byKey(_btn));
      expect(s.width, greaterThanOrEqualTo(48));
      expect(s.height, greaterThanOrEqualTo(48));
    });

    _t('🔴 الشريطُ العلويّ مخفيّ ⇒ المدخلُ ظاهرٌ ويفتح اللوحة', (tester) async {
      await _pump(tester,
          roleName: 'محاسب',
          permissions: const [PermissionCodes.reportsView],
          topBar: false);
      expect(find.byType(ScreenTabsBar), findsNothing);
      expect(find.byKey(_btn), findsOneWidget);
      await tester.tap(find.byKey(_btn));
      await _settle(tester);
      expect(find.byKey(_panel), findsOneWidget);
      expect(find.byKey(_btn), findsNothing, reason: 'اللوحةُ مفتوحة: لا مدخل');
    });

    _t('الكاشيرُ والشريطُ مخفيّ ⇒ لا مدخل', (tester) async {
      await _pump(tester,
          roleName: 'كاشير',
          permissions: const ['pos_access'],
          topBar: false);
      expect(find.byKey(_btn), findsNothing);
    });
  });

  group('(ن) «افتح الشاشة» بحراسة الظهور', () {
    Future<void> openAnswer(WidgetTester tester) async {
      await tester.tap(find.byKey(_btn));
      await _settle(tester);
      await tester.enterText(
          find.byKey(const Key('assistant_input')), 'كيف أقفل الشهر؟');
      await tester.tap(find.byKey(const Key('assistant_send_btn')));
      await _settle(tester);
      final b = find.byKey(const Key('assistant_open_screen_btn'));
      await tester.ensureVisible(b);
      await tester.tap(b);
      await _settle(tester);
    }

    const perms = [
      PermissionCodes.reportsView,
      PermissionCodes.settingsView,
      FiscalPermissionCodes.fiscalPeriodClose,
    ];

    _t('🔴 شاشةٌ مسموحة ⇒ تُفتح فعلاً', (tester) async {
      final nav = <int>[];
      await _pump(tester,
          roleName: 'محاسب',
          permissions: perms,
          allowed: [ScreenId.fiscalYear.navigationIndex],
          package: {ScreenId.fiscalYear},
          onNavigate: nav.add);
      await openAnswer(tester);
      expect(nav, [ScreenId.fiscalYear.navigationIndex]);
      expect(find.byKey(const Key('assistant_nav_notice')), findsNothing);
    });

    _t('🔴 ضمن الباقة وتنقصه صلاحية ⇒ «تحتاج صلاحية «…» من مدير النظام»',
        (tester) async {
      final nav = <int>[];
      await _pump(tester,
          roleName: 'محاسب',
          permissions: perms,
          allowed: const [],
          package: {ScreenId.fiscalYear},
          onNavigate: nav.add);
      await openAnswer(tester);
      final name =
          PermissionRegistry.byLegacyCode(PermissionCodes.settingsView)!.nameAr;
      expect(nav, isEmpty);
      expect(find.byKey(const Key('assistant_nav_notice')), findsOneWidget);
      expect(find.text('تحتاج صلاحية «$name» — يمنحها مدير النظام.'), findsOneWidget);
      expect(find.text('هذه الشاشة ليست ضمن باقتك الحالية.'), findsNothing);
    });

    _t('🔴 خارجَ الباقة ⇒ لا زرَّ «افتح الشاشة» أصلاً (لا رفضَ ولا تنقّل)',
        (tester) async {
      final nav = <int>[];
      await _pump(tester,
          roleName: 'محاسب',
          permissions: perms,
          allowed: [ScreenId.fiscalYear.navigationIndex],
          package: {ScreenId.dashboard},
          onNavigate: nav.add);
      await tester.tap(find.byKey(_btn));
      await _settle(tester);
      await tester.enterText(
          find.byKey(const Key('assistant_input')), 'كيف أقفل الشهر؟');
      await tester.tap(find.byKey(const Key('assistant_send_btn')));
      await _settle(tester);
      expect(find.byKey(const Key('assistant_answer_bubble')), findsWidgets);
      expect(find.byKey(const Key('assistant_open_screen_btn')), findsNothing);
      expect(nav, isEmpty);
    });
  });
  group('(ي) الزرُّ العائم مخفيٌّ في شاشة السلّة والاختصارُ يعمل', () {
    const perms = [PermissionCodes.reportsView];

    _t('🔴 شاشةُ نقطة البيع/البيع السريع ⇒ لا زرَّ عائماً', (tester) async {
      await _pump(tester,
          roleName: 'محاسب', permissions: perms, index: AppScreen.pos.value);
      expect(find.byKey(_btn), findsNothing);
    });

    _t('🔴 شاشةٌ أخرى ⇒ الزرُّ ظاهر', (tester) async {
      await _pump(tester,
          roleName: 'محاسب',
          permissions: perms,
          index: AppScreen.dashboard.value);
      expect(find.byKey(_btn), findsOneWidget);
    });

    _t('🔴 Ctrl+Shift+A يفتح اللوحةَ في شاشة البيع رغم إخفاء الزرّ',
        (tester) async {
      await _pump(tester,
          roleName: 'محاسب', permissions: perms, index: AppScreen.pos.value);
      await tester.tap(find.byKey(const Key('probe')));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await _settle(tester);
      expect(find.byKey(_panel), findsOneWidget);
      expect(find.byKey(_btn), findsNothing);
    });
  });

  // DEFECT-311: الزرُّ العائم لا يبقى فوق اللوحة (دائرةٌ تغطّي نصَّ الجواب).
  group('(ك) الزرُّ العائم مخفيٌّ ما دامت اللوحةُ مفتوحة', () {
    const perms = [PermissionCodes.reportsView];

    for (final scale in [1.0, 1.3]) {
      for (final locale in [const Locale('ar'), const Locale('en')]) {
        _t('🔴 خطّ $scale / ${locale.languageCode}: مخفيٌّ والوحةُ مفتوحة '
            'وظاهرٌ بعد الإغلاق', (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view.physicalSize = const Size(1400, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await tester.pumpWidget(_app(
            roleName: 'محاسب',
            isSystem: false,
            settings: AssistantSettings.defaults,
            permissions: perms,
            locale: locale,
          ));
          await _settle(tester);
          expect(find.byKey(_btn), findsOneWidget);
          await tester.tap(find.byKey(_btn));
          await _settle(tester);
          expect(find.byKey(_panel), findsOneWidget);
          expect(find.byKey(_btn), findsNothing, reason: 'اللوحةُ مفتوحة');
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const Key('assistant_close_btn')));
          await _settle(tester);
          expect(find.byKey(_panel), findsNothing);
          expect(find.byKey(_btn), findsOneWidget, reason: 'أُغلقت اللوحة');
          expect(tester.takeException(), isNull);
        });
      }
    }

    _t('🔴 Ctrl+Shift+A يبدّل اللوحةَ والزرُّ يتبعها', (tester) async {
      await _pump(tester, roleName: 'محاسب', permissions: perms);
      await tester.tap(find.byKey(const Key('probe')));
      await tester.pump();
      Future<void> chord() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await _settle(tester);
      }

      await chord();
      expect(find.byKey(_panel), findsOneWidget);
      expect(find.byKey(_btn), findsNothing);
      await chord();
      expect(find.byKey(_panel), findsNothing);
      expect(find.byKey(_btn), findsOneWidget);
    });
  });
}
