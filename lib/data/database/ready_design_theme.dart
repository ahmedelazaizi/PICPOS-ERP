// لونُ المعرض: يُطبَّق على ملفّ التصميم **قبل** التثبيت أو بناءِ المصغَّرة،
// فيُثبَّت التصميمُ ملوَّناً بلا أيِّ تعديلٍ لاحق. تصميمٌ بلا `theme` (غيرُ
// قابلٍ للتلوين) يعود كما هو.

import 'dart:convert';

import '../../domain/models/ready_gallery.dart';
import '../../domain/printing/template_theme.dart';
import '../../domain/printing/template_theme_palette.dart';

/// ثيمُ التصميم الافتراضيُّ المكتوبُ في ملفّه، أو `null` إن لم يحمل أدواراً.
TemplateTheme? readyDesignTheme(Map<String, dynamic> design) {
  final table = design['tableSettings'];
  return table is Map ? TemplateTheme.fromJson(table['theme']) : null;
}

/// الثيمُ الذي يُثبَّت به [design] لهذا [choice] — `null` ⇒ كما هو.
TemplateTheme? readyThemeFor(
  Map<String, dynamic> design,
  ReadyThemeChoice? choice,
) {
  final base = readyDesignTheme(design);
  if (base == null || choice == null || choice.isDefault) return null;
  final thermal = isThermalPaperLabel('${design['paperSize']}'.toLowerCase());
  final gray = choice.grayscale && thermal;
  final accent = choice.accent;
  return accent == null
      ? base.copyWith(grayscale: gray)
      : TemplateTheme.fromAccent(accent, grayscale: gray);
}

/// نصُّ ملفّ التصميم بعد تطبيق [choice] (أو كما هو عند عدمه).
String applyReadyThemeChoice(String asset, ReadyThemeChoice? choice) {
  if (choice == null || choice.isDefault) return asset;
  final data = jsonDecode(asset) as Map<String, dynamic>;
  final theme = readyThemeFor(data, choice);
  if (theme == null) return asset;
  (data['tableSettings'] as Map<String, dynamic>)['theme'] = theme.toJson();
  return jsonEncode(data);
}
