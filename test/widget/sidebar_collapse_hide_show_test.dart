// قرار المالك (2026-11-20): «زر الطي يطوي القائمة، وزر الإخفاء يخفيها، وزر
// الثلاث شرط (☰) يفتحها، ولكلٍّ منها صلاحية في الصلاحيات».
//
// ثلاثةُ أفعالٍ مستقلّة، لكلٍّ كودُه:
//   • system_sidebar_collapse — طيٌّ 200 ↔ 56 بكسل (أيقونات فقط)
//   • system_sidebar_hide     — إخفاءٌ كامل (المحتوى يمتدّ)
//   • system_sidebar_show     — ☰ يفتح القائمة (من المخفيّة ومن المطويّة) بلا كلمة مرور
//
// ويُحفظ الوضعُ لكلّ مستخدمٍ على الجهاز ويُعاد تطبيقه عند الإقلاع. والتخطيطُ
// يتبع قيودَ الحاوية لا النافذة كلَّها (LayoutBuilder).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/enums/app_screen.dart';
import 'package:picpos_erp/core/i18n/locale_provider.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:picpos_erp/presentation/shell/screen_tabs_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sidebarKey = ValueKey('appShellSidebar');
const _collapseKey = ValueKey('sidebarCollapseButton');
const _hideKey = ValueKey('sidebarHideButton');
const _showKey = ValueKey('sidebarShowMenuButton');
const _unlockKey = ValueKey('sidebarUnlockButton');
const _contentProbeKey = ValueKey('contentProbe');

class _TestCfdController extends CfdController {
  @override
  void build() {}
}

class _TestThemeModeNotifier extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.light;
}

class _TestLocaleNotifier extends UserLocaleNotifier {
  _TestLocaleNotifier(this.initialLocale);

  final Locale initialLocale;

  @override
  Locale build() {
    I18nCatalog.setLocale(initialLocale);
    return initialLocale;
  }

  @override
  Future<void> setLocale(Locale locale) async {
    final normalized = localeForCode(locale.languageCode);
    state = normalized;
    I18nCatalog.setLocale(normalized);
  }
}

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this.roleName, this.userId);

  final String roleName;
  final int userId;

  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
      id: 1,
      name: roleName,
      isSystemRole: false,
      createdAt: now,
      rowVersion: 1,
    );
    final user = User(
      id: userId,
      username: 'u$userId',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'u$userId',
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

const _allThree = [
  PermissionCodes.systemSidebarCollapse,
  PermissionCodes.systemSidebarHide,
  PermissionCodes.systemSidebarShow,
];

List<NavItemDef> _navItems() => const [
      NavItemDef(
        icon: PhosphorIconsBold.shoppingCart,
        label: 'المبيعات',
        index: 0,
        group: 'sales',
      ),
    ];

Widget _app({
  required Locale locale,
  String roleName = 'محاسب',
  int userId = 7,
  List<String> permissions = _allThree,
}) {
  return ProviderScope(
    overrides: [
      userLocaleProvider.overrideWith(() => _TestLocaleNotifier(locale)),
      cfdControllerProvider.overrideWith(_TestCfdController.new),
      authProvider.overrideWith(() => _FixedAuthNotifier(roleName, userId)),
      userNavItemsProvider.overrideWith((ref) async => _navItems()),
      currentUserPermissionsProvider.overrideWith((ref) async => permissions),
      userRoleProvider.overrideWith((ref) async => null),
      showTopBarProvider.overrideWith((ref) async => true),
      themeModeProvider.overrideWith(_TestThemeModeNotifier.new),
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
        currentIndex: AppScreen.settings.value,
        onNavigate: (_) {},
        tabs: const [
          ScreenTabView(
            index: 12,
            label: 'الإعدادات',
            icon: PhosphorIconsBold.gear,
          ),
        ],
        onSelectTab: (_) {},
        onCloseTab: (_) {},
        // محتوىٌ يقيس قيدَ الحاوية: لو قرأ MediaQuery لما تغيّر عند الطيّ.
        child: LayoutBuilder(
          builder: (context, c) => SizedBox(
            key: _contentProbeKey,
            width: c.maxWidth,
            height: 10,
          ),
        ),
      ),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  Locale? locale,
  String roleName = 'محاسب',
  int userId = 7,
  List<String> permissions = _allThree,
  double width = 1280,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _app(
      locale: locale ?? defaultUserLocale,
      roleName: roleName,
      userId: userId,
      permissions: permissions,
    ),
  );
  // الاستردادُ من التفضيلات يجري بعد الإطار الأول ثم تتحرّك القائمةُ.
  await _settle(tester);
  await _settle(tester);
}

// أوّلُ pump يبني الإطارَ فتبدأ الحركةُ الضمنية، وبعده يمضي زمنُها.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

double _sidebarWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(_sidebarKey)).width;

double _contentWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(_contentProbeKey)).width;


/// يفكّ الشجرة ويفرّغ مؤقّتات تيارات drift بعد كلّ اختبار (وإلا يفشل
/// فحصُ «Timer is still pending» الذي لا علاقة له بسلوك القائمة).
void _t(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    await body(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 50));
  });
}
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    I18nCatalog.setCatalog({
      'المبيعات': 'Sales',
      'الإعدادات': 'Settings',
      'طي': 'Collapse',
      'إخفاء': 'Hide',
      'إغلاق': 'Close',
      'فتح القائمة': 'Open menu',
    });
  });

  tearDown(() {
    I18nCatalog.setCatalog(const {});
    I18nCatalog.setLocale(defaultUserLocale);
  });

  group('الطيّ والفتح', () {
    _t('الافتراضيّ: القائمة ظاهرةٌ ومفتوحةٌ 200', (tester) async {
      await _pump(tester);
      expect(_sidebarWidth(tester), 200);
      expect(find.byKey(_collapseKey), findsOneWidget);
      expect(find.byKey(_hideKey), findsOneWidget);
    });

    _t('«طي» يضيّقها إلى 56 و☰ يعيدها إلى 200', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_collapseKey));
      await _settle(tester);
      expect(_sidebarWidth(tester), 56);

      await tester.tap(find.byKey(_showKey));
      await _settle(tester);
      expect(_sidebarWidth(tester), 200);
    });

    _t('من يملك «الطيّ» بلا «الإظهار» يوسّعها بزرّ الطيّ نفسه', (
      tester,
    ) async {
      await _pump(
        tester,
        permissions: const [PermissionCodes.systemSidebarCollapse],
      );
      await tester.tap(find.byKey(_collapseKey));
      await _settle(tester);
      expect(_sidebarWidth(tester), 56);
      expect(find.byKey(_showKey), findsNothing);

      await tester.tap(find.byKey(_collapseKey));
      await _settle(tester);
      expect(_sidebarWidth(tester), 200);
    });
  });

  group('الإخفاء والإظهار', () {
    _t('«إخفاء» يخفيها فيظهر ☰ ويفتحها بلا كلمة مرور', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      expect(_sidebarWidth(tester), 0);
      expect(find.byKey(_showKey), findsOneWidget);

      await tester.tap(find.byKey(_showKey));
      await _settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(_sidebarWidth(tester), 200);
    });

    _t('الإخفاء لا يُسقط رفعَ الصلاحية ولا يطلب شيئاً', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });

    _t('المحتوى يمتدّ فور الطيّ والإخفاء ويعود عند الفتح', (
      tester,
    ) async {
      await _pump(tester);
      expect(_contentWidth(tester), 1280 - 200);

      await tester.tap(find.byKey(_collapseKey));
      await _settle(tester);
      expect(_contentWidth(tester), 1280 - 56);

      await tester.tap(find.byKey(_showKey));
      await _settle(tester);
      expect(_contentWidth(tester), 1280 - 200);

      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      expect(_contentWidth(tester), 1280);
    });
  });

  group('الصلاحيات', () {
    _t('بلا أيٍّ منها: لا طيَّ ولا إخفاء ولا ☰', (tester) async {
      await _pump(tester, permissions: const []);
      expect(_sidebarWidth(tester), 200);
      expect(find.byKey(_collapseKey), findsNothing);
      expect(find.byKey(_hideKey), findsNothing);
      expect(find.byKey(_showKey), findsNothing);
    });

    _t('صلاحيةُ الإخفاء وحدها: زرُّ الإخفاء فقط', (tester) async {
      await _pump(
        tester,
        permissions: const [PermissionCodes.systemSidebarHide],
      );
      expect(find.byKey(_hideKey), findsOneWidget);
      expect(find.byKey(_collapseKey), findsNothing);
      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      // لا «إظهار» ⇒ لا ☰؛ والمخرجُ زرُّ الإنقاذ بكلمة المرور القائم.
      expect(find.byKey(_showKey), findsNothing);
      expect(find.byKey(_unlockKey), findsOneWidget);
    });

    _t('صلاحيةُ الطيّ وحدها: لا زرَّ إخفاء', (tester) async {
      await _pump(
        tester,
        permissions: const [PermissionCodes.systemSidebarCollapse],
      );
      expect(find.byKey(_collapseKey), findsOneWidget);
      expect(find.byKey(_hideKey), findsNothing);
    });

    _t('مدير النظام يملك الثلاثة دائماً ولو خلت قائمةُ صلاحياته', (
      tester,
    ) async {
      await _pump(tester, roleName: 'مدير النظام', permissions: const []);
      expect(find.byKey(_collapseKey), findsOneWidget);
      expect(find.byKey(_hideKey), findsOneWidget);
      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      expect(find.byKey(_showKey), findsOneWidget);
    });

    _t('الكاشير: مخفيّةٌ افتراضياً بلا ☰ وفيها زرُّ الإنقاذ', (
      tester,
    ) async {
      await _pump(tester, roleName: 'كاشير', permissions: const []);
      expect(_sidebarWidth(tester), 0);
      expect(find.byKey(_showKey), findsNothing);
      expect(find.byKey(_unlockKey), findsOneWidget);
    });

    _t('إظهارٌ محفوظٌ بلا صلاحيةِ الإخفاء لا يحبس صاحبَه', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'sidebar_mode_v1_u7': 'hidden'});
      await _pump(
        tester,
        permissions: const [PermissionCodes.systemSidebarCollapse],
      );
      expect(_sidebarWidth(tester), 200);
    });
  });

  group('الحفظ بين الجلسات لكلّ مستخدم', () {
    _t('الطيّ يُحفظ ويُعاد تطبيقه عند إقلاعٍ جديد', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_collapseKey));
      await _settle(tester);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('sidebar_mode_v1_u7'), 'collapsed');

      // إقلاعٌ جديد: شجرةٌ جديدةٌ بنفس التفضيلات.
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(_sidebarWidth(tester), 56);
    });

    _t('الإخفاء يُحفظ ويُعاد تطبيقه', (tester) async {
      await _pump(tester);
      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(_sidebarWidth(tester), 0);
      expect(find.byKey(_showKey), findsOneWidget);
    });

    _t('الفتحُ يمسح الحفظ ويعود الافتراضيّ', (tester) async {
      SharedPreferences.setMockInitialValues({'sidebar_mode_v1_u7': 'hidden'});
      await _pump(tester);
      await tester.tap(find.byKey(_showKey));
      await _settle(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await _pump(tester);
      expect(_sidebarWidth(tester), 200);
    });

    _t('التفضيلُ خاصٌّ بالمستخدم: غيرُه يرى الافتراضيّ', (tester) async {
      SharedPreferences.setMockInitialValues({
        'sidebar_mode_v1_u7': 'collapsed',
      });
      await _pump(tester, userId: 8);
      expect(_sidebarWidth(tester), 200);
    });
  });

  group('الاتجاه', () {
    _t('RTL: القائمة على اليمين و☰ في طرف البداية (يمين)', (
      tester,
    ) async {
      await _pump(tester, locale: defaultUserLocale);
      final r = tester.getRect(find.byKey(_sidebarKey));
      expect(r.right, 1280);

      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      final fab = tester.getRect(find.byKey(_showKey));
      expect(fab.center.dx, greaterThan(640));
    });

    _t('LTR: القائمة على اليسار و☰ في طرف البداية (يسار)', (
      tester,
    ) async {
      await _pump(tester, locale: englishUserLocale);
      final r = tester.getRect(find.byKey(_sidebarKey));
      expect(r.left, 0);

      await tester.tap(find.byKey(_hideKey));
      await _settle(tester);
      final fab = tester.getRect(find.byKey(_showKey));
      expect(fab.center.dx, lessThan(640));
    });

    _t('اللغتان: لا تجاوزَ في الأوضاع الثلاثة', (tester) async {
      for (final locale in [defaultUserLocale, englishUserLocale]) {
        await _pump(tester, locale: locale);
        await tester.tap(find.byKey(_collapseKey));
        await _settle(tester);
        await tester.tap(find.byKey(_showKey));
        await _settle(tester);
        await tester.tap(find.byKey(_hideKey));
        await _settle(tester);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        SharedPreferences.setMockInitialValues({});
      }
    });
  });
}
