// CON-AG (الجزء 2): قسمُ «الفوترة الإلكترونية: التفعيل» لمدير النظام مخفيٌّ في
// «لايت» (يُدار من Avalon) — لا في القائمة ولا في البحث؛ و«الكاملة» كما كانت.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/settings_picpos_screen.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/settings_nav_rail.dart';

const _title = 'الفوترة الإلكترونية: التفعيل';

class _AdminAuth extends AuthNotifier {
  @override
  AuthState build() {
    final now = DateTime.now();
    final role = Role(
        id: 1,
        name: 'مدير النظام',
        isSystemRole: true,
        createdAt: now,
        rowVersion: 1);
    final user = User(
      id: 1,
      username: 'a',
      passwordHash: '',
      passwordSalt: '',
      displayName: 'a',
      roleId: 1,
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

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  Future<void> pumpScreen(WidgetTester tester, String edition) async {
    EffectiveEdition.debugOverride = edition;
    tester.view.physicalSize = const Size(1366, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting();
    await tester.runAsync(() => db.getBranches());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(_AdminAuth.new),
        featureFlagsProvider
            .overrideWithValue(AppConfig.features.copyWith(hrEnabled: true)),
        currentUserPermissionsProvider
            .overrideWith((ref) async => ['system_admin']),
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
        home: const SettingsPicposScreen(),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(SettingsNavRail).evaluate().isNotEmpty) break;
    }
    expect(find.byType(SettingsNavRail), findsOneWidget);
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(seconds: 2));
    }
  }

  Finder nav(String text) => find.descendant(
      of: find.byType(SettingsNavRail),
      matching: find.text(text),
      skipOffstage: false);

  Future<void> search(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, 'فوترة');
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('lite: لا قسمَ تفعيل الفوترة في القائمة ولا في البحث',
      (tester) async {
    await pumpScreen(tester, 'lite');
    // الأساسُ سليم: مديرُ النظام يرى قسمَ «المساعد الذكي» المماثل.
    expect(nav('المساعد الذكي'), findsOneWidget);
    expect(nav(_title), findsNothing);
    await search(tester);
    expect(find.text(_title, skipOffstage: false), findsNothing);
    await dispose(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('full: القسمُ ظاهرٌ في القائمة ويعيده البحث', (tester) async {
    await pumpScreen(tester, 'full');
    expect(nav(_title), findsOneWidget);
    await search(tester);
    expect(find.text(_title, skipOffstage: false), findsWidgets);
    await dispose(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
