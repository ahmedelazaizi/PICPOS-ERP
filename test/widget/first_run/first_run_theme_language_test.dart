// HOME-1 (2) — الخطوة الأولى: فاتح/داكن بجانب اللغة، ويُطبَّقان فوراً ويُحفظان.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/theme_mode_provider.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_texts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'first_run_test_kit.dart';

class _Settings implements ISettingsRepository {
  final values = <String, String>{};

  @override
  Future<String?> getSetting(String key) async => values[key];

  @override
  Future<void> saveSetting(String key, String value) async =>
      values[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

bool _selected(WidgetTester tester, String key) =>
    tester.widget<ChoiceChip>(find.byKey(Key(key))).selected;

Brightness _brightness(WidgetTester tester) => Theme.of(
  tester.element(find.byKey(const Key('first_run_step_title'))),
).brightness;

Future<String?> _savedTheme() async =>
    (await SharedPreferences.getInstance()).getString('app_theme_mode');

void main() {
  setUpAll(loadEnglishCatalog);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => useLocale(english: false));

  testWidgets('فاتحٌ أوّلَ تشغيل، والزرّان يبدّلان الوضعَ فوراً ويحفظانه', (
    tester,
  ) async {
    useLocale(english: false);
    final h = FirstRunHarness();
    await h.pump(tester);

    expect(_selected(tester, 'first_run_theme_light'), isTrue);
    expect(_selected(tester, 'first_run_theme_dark'), isFalse);

    await tapKey(tester, 'first_run_theme_dark');
    await tester.pumpAndSettle();
    expect(h.container.read(themeModeProvider), ThemeMode.dark);
    expect(_brightness(tester), Brightness.dark);
    expect(_selected(tester, 'first_run_theme_dark'), isTrue);
    expect(await _savedTheme(), 'dark');

    await tapKey(tester, 'first_run_theme_light');
    await tester.pumpAndSettle();
    expect(_brightness(tester), Brightness.light);
    expect(_selected(tester, 'first_run_theme_light'), isTrue);
    expect(await _savedTheme(), 'light');
    await h.teardown(tester);
  });

  testWidgets('تبديلُ اللغة يعيد رسمَ الخطوة فوراً ويحفظ لغةَ الجهاز', (
    tester,
  ) async {
    useLocale(english: false);
    final settings = _Settings();
    final h = FirstRunHarness(
      extraOverrides: [
        settingsRepositoryProvider.overrideWithValue(settings),
      ],
    );
    await h.pump(tester);
    final arabicTitle = firstRunPathTitle(FirstRunPath.standalone);

    await tapKey(tester, 'first_run_lang_en');
    await tester.pumpAndSettle();
    expect(_selected(tester, 'first_run_lang_en'), isTrue);
    expect(_selected(tester, 'first_run_lang_ar'), isFalse);
    final englishTitle = firstRunPathTitle(FirstRunPath.standalone);
    expect(englishTitle, isNot(arabicTitle));
    expect(find.text(englishTitle), findsWidgets);
    expect(find.text(tr('فاتح')), findsOneWidget);
    expect(settings.values['device_locale'], 'en');

    await tapKey(tester, 'first_run_lang_ar');
    await tester.pumpAndSettle();
    expect(_selected(tester, 'first_run_lang_ar'), isTrue);
    expect(find.text(arabicTitle), findsWidgets);
    expect(settings.values['device_locale'], 'ar');
    await h.teardown(tester);
  });
}
