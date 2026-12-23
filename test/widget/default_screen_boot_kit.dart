// أدواتُ إقلاع `MainScreen` لاختبارات الشاشة الأولى (HOME-1). اختبارُ إقلاعٍ
// واحدٌ لكلّ ملفّ: مهامُّ إقلاع `MainScreen` ساكنةٌ على مستوى العملية.
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/app_main_screen.dart';
import 'package:picpos_erp/core/config/app_config.dart';
import 'package:picpos_erp/core/config/business_profile_provider.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/guest_order_requests_provider.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/l10n/app_localizations.dart';
import 'package:picpos_erp/presentation/pos/providers/cfd_controller.dart';
import 'package:picpos_erp/presentation/shell/app_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CfdController extends CfdController {
  @override
  void build() {}
}

class _BusinessProfileNotifier extends BusinessProfileNotifier {
  @override
  BusinessProfile build() => BusinessProfile.unified;
}

/// مستخدمٌ خُزِّنت له شاشةٌ افتراضيّةٌ لا أثرَ لها على شاشة البدء.
UserWithRole bootUser(int id, String roleName) {
  final now = DateTime.now();
  return UserWithRole(
    user: User(
      id: id,
      username: 'u$id',
      passwordHash: '',
      passwordSalt: '',
      displayName: roleName,
      roleId: id,
      defaultScreen: 'products',
      isLocked: false,
      isActive: true,
      discountLimitIsPercent: true,
      forcePasswordChange: false,
      createdAt: now,
      rowVersion: 1,
    ),
    role: Role(
      id: id,
      name: roleName,
      isSystemRole: id == 1,
      createdAt: now,
      rowVersion: 1,
    ),
  );
}

class BootAuthNotifier extends AuthNotifier {
  BootAuthNotifier(this.initial);
  final UserWithRole initial;

  @override
  AuthState build() => _stateFor(initial);

  /// يبدّل مستخدمَ الجلسة والهيكلُ قائم (بلا شاشة دخول).
  void use(UserWithRole user) => state = _stateFor(user);

  static AuthState _stateFor(UserWithRole user) {
    final now = DateTime.now();
    return AuthState(
      userWithRole: user,
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
    );
  }
}

Future<void> settleShell(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  Object? error;
  while ((error = tester.takeException()) != null) {
    final text = '$error';
    if (!text.contains('overflow') &&
        !text.contains('RenderFlex') &&
        !text.contains('was not laid out') &&
        !text.contains('Multiple exceptions')) {
      throw TestFailure('Unexpected widget exception: $text');
    }
  }
}

AppShell appShell(WidgetTester tester) =>
    tester.widget<AppShell>(find.byType(AppShell));

/// يقلع `MainScreen` لـ[user] والمسموحُ له ما تعيده [allowed].
Future<ProviderContainer> pumpMainScreen(
  WidgetTester tester, {
  required UserWithRole user,
  required List<int> Function(AuthState auth) allowed,
}) async {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  AppConfig.updateProfile(BusinessProfile.unified);
  AppConfig.updateFeatures(FeaturePolicy.fromProfile(BusinessProfile.unified));

  final db = AppDatabase.forTesting();
  await tester.runAsync(() => db.getBranches());

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(() => BootAuthNotifier(user)),
        cfdControllerProvider.overrideWith(_CfdController.new),
        businessProfileProvider.overrideWith(_BusinessProfileNotifier.new),
        userAllowedScreensProvider.overrideWith(
          (ref) async => allowed(ref.watch(authProvider)),
        ),
        userNavItemsProvider.overrideWith((ref) async => kAllNavItemDefs),
        currentUserPermissionsProvider.overrideWith(
          (ref) async => <String>['pos_access'],
        ),
        userRoleProvider.overrideWith((ref) async => null),
        showTopBarProvider.overrideWith((ref) async => true),
        guestOrderRequestsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const MainScreen(),
      ),
    ),
  );
  await settleShell(tester);
  return ProviderScope.containerOf(tester.element(find.byType(MainScreen)));
}

Future<void> tearDownShell(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(minutes: 2));
}
