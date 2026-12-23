// HOME-1 (1) — أول تشغيل فاتح دائماً، والاختيار المحفوظ يُحترم.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/theme_mode_provider.dart';
import 'package:picpos_erp/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _key = 'app_theme_mode';

Future<ThemeMode> _load(Map<String, Object> values) {
  SharedPreferences.setMockInitialValues(values);
  return ThemeService().getThemeMode();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('لا قيمةَ محفوظة ⇒ فاتح', () async {
    expect(await _load({}), ThemeMode.light);
  });

  test('خطأُ القراءة أو قيمةٌ غيرُ مفهومة ⇒ فاتح', () async {
    expect(await _load({_key: 5}), ThemeMode.light);
    expect(await _load({_key: 'sepia'}), ThemeMode.light);
  });

  test('الاختيارُ المحفوظ يُحترم، ومنه «تلقائي»', () async {
    for (final mode in ThemeMode.values) {
      expect(await _load({_key: mode.name}), mode, reason: mode.name);
    }
  });

  test('المزوّدُ قبل التحميل ⇒ فاتح', () {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    expect(c.read(themeModeProvider), ThemeMode.light);
  });
}
