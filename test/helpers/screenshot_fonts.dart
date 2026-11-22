import 'package:flutter/services.dart';

import 'real_cairo_font.dart';

/// خطوطُ لقطات المراجعة البصريّة: Cairo الحقيقيّ (النصوصُ العربية) + أيقونات
/// Phosphor (Bold وRegular) + MaterialIcons — فلا تظهر الأيقونات مربّعاتٍ.
///
/// بيئةُ `flutter_test` لا تحمّل خطوطَ الحزم المعلَنة في pubspec الحزمة تلقائياً؛
/// اسمُ العائلة المسجَّل هو `packages/<pkg>/<family>` (كما يطلبه `IconData` ذو
/// `fontPackage`). **لا نبتلع الأخطاء**: لو تعذّر الأصلُ فشل الاختبارُ بدل
/// لقطةٍ مربّعاتٍ صامتة.
Future<void> loadScreenshotFonts() async {
  await loadRealCairoFont();
  const pkg = 'packages/phosphor_flutter';
  for (final f in const [
    ('PhosphorBold', 'Phosphor-Bold.ttf'),
    ('PhosphorRegular', 'Phosphor.ttf'),
  ]) {
    final loader = FontLoader('$pkg/${f.$1}')
      ..addFont(rootBundle.load('$pkg/lib/fonts/${f.$2}'));
    await loader.load();
  }
  final material = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await material.load();
}
