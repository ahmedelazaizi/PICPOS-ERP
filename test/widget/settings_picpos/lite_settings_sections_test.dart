// CON-Z (الدفعة 3): شاشةُ الإعدادات في «لايت» لا تعرض قسمَ المالية بعنوان
// المحاسبة ولا كتلةَ الفوترة الإلكترونية ولا قسمَ الموارد البشرية؛ و«الكاملة»
// تعرضها كما كانت.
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

void main() {
  tearDown(() => EffectiveEdition.debugOverride = null);

  Future<void> pumpScreen(WidgetTester tester, String edition) async {
    EffectiveEdition.debugOverride = edition;
    // نافذةٌ طويلة: كلُّ عناصر العمود تُبنى فيصحّ ادّعاءُ غياب عنصرٍ منها.
    tester.view.physicalSize = const Size(1366, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting();
    await tester.runAsync(() => db.getBranches());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        // الموارد البشرية مفعَّلةٌ في السياسة: الحجبُ هنا بالإصدار لا بالسياسة.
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

  testWidgets('lite: لا «المالية والمحاسبة» ولا «شؤون الموظفين»', (tester) async {
    await pumpScreen(tester, 'lite');
    expect(nav('المالية والمحاسبة'), findsNothing);
    expect(nav('شؤون الموظفين'), findsNothing);
    expect(nav('التكلفة والائتمان'), findsOneWidget);
    await dispose(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('lite: قسمُ التكلفة بلا كتلة الفوترة الإلكترونية ولا ربط الحسابات',
      (tester) async {
    await pumpScreen(tester, 'lite');
    await tester.tap(nav('التكلفة والائتمان'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الحد الائتماني', skipOffstage: false), findsWidgets);
    expect(find.text('الفوترة الإلكترونية', skipOffstage: false), findsNothing);
    expect(find.text('ربط الحسابات', skipOffstage: false), findsNothing);
    await dispose(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('full: العنوانُ والقسمُ كما كانا', (tester) async {
    await pumpScreen(tester, 'full');
    expect(nav('المالية والمحاسبة'), findsOneWidget);
    expect(nav('شؤون الموظفين'), findsOneWidget);
    expect(nav('التكلفة والائتمان'), findsNothing);
    await tester.tap(nav('المالية والمحاسبة'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('ربط الحسابات', skipOffstage: false), findsWidgets);
    await dispose(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
