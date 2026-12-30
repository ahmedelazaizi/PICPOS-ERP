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
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/settings_picpos_screen.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/settings_nav_rail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/lite_accounting_terms.dart';
import '../../helpers/pumped_db.dart';

void main() {
  setUp(() {
    // سلسلةُ كتابة السجلّ ساكنةٌ: ملفُّها يعلّق الاختبارَ التالي في الملف نفسِه.
    DiagnosticLogger.enableTestMode();
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => EffectiveEdition.debugOverride = null);

  Future<void> pumpScreen(WidgetTester tester, String edition) async {
    EffectiveEdition.debugOverride = edition;
    // نافذةٌ طويلة: كلُّ عناصر العمود تُبنى فيصحّ ادّعاءُ غياب عنصرٍ منها.
    tester.view.physicalSize = const Size(1366, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase.forTesting();
    await pumpedDb(tester, () => db.getBranches());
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

  /// يفتح كلَّ أقسام الإعدادات واحداً واحداً ويجمع ما رُسم فيها.
  Future<Set<String>> walk(WidgetTester tester) async {
    final titles = <String>{
      for (final e in find
          .descendant(
              of: find.byType(SettingsNavRail),
              matching: find.byType(Text),
              skipOffstage: false)
          .evaluate())
        (e.widget as Text).data ?? '',
    }..remove('');
    final shown = <String>{};
    for (final title in titles) {
      if (nav(title).evaluate().isEmpty) continue;
      await tester.tap(nav(title).first, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
      shown.addAll(shownTexts(tester));
    }
    return shown;
  }

  const fullTiles = [
    'أسعار الصرف وإعادة التقييم',
    'تدقيق أرصدة الأطراف',
    'حصر الفروع وتشخيص القيود',
    'ربط الحسابات',
  ];

  testWidgets('lite: كلُّ أقسام الإعدادات بلا مصطلح محاسبيّ', (tester) async {
    await pumpScreen(tester, 'lite');
    final shown = await walk(tester);
    expect(shown.where(accountingTerms.hasMatch), isEmpty);
    for (final t in fullTiles) {
      expect(shown, isNot(contains(t)));
    }
    // أسعارُ الصرف وأدواتُ الصيانة تبقى بلا شقّها المحاسبيّ.
    expect(shown, containsAll(['أسعار الصرف', 'أدوات صيانة المسؤول']));
    await dispose(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));

  testWidgets('full: مربعاتُ المحاسبة في الإعدادات كلُّها باقية', (tester) async {
    await pumpScreen(tester, 'full');
    expect(await walk(tester), containsAll(fullTiles));
    await dispose(tester);
  }, timeout: const Timeout(Duration(minutes: 3)));
}