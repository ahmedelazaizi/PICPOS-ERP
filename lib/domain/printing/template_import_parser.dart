// فحصُ ملفِّ قالبٍ مستورَد — نقيٌّ بلا قاعدةٍ ولا ودجت.
//
// يُفحص **قبل** أن يلمس شيءٌ القاعدةَ: ملفٌّ تالفٌ يُرفض برسالةٍ عربيّةٍ تقول
// السبب (تالف · ليس قالباً · أحدث من البرنامج · حقلٌ ناقص) بدل استثناءٍ خامٍ
// يُعرض للمالك. وما يمرّ يخرج **مُعقَّماً**: بلا رابطات وغيرَ افتراضيّ، فالمستورَدُ
// قالبٌ جديدٌ لا يخطف مستنداً ولا يغيّر الافتراضيّ.

import 'dart:convert';

import '../../core/i18n/tr.dart';

/// أعلى نسخةِ ملفٍّ يفهمها `importTemplateFromJson` (‏`schemaVersion` ≤ 2).
const int kSupportedTemplateSchemaVersion = 2;

/// قالبٌ صالحٌ للاستيراد: خريطةُ الملف بعد التعقيم.
class ParsedTemplate {
  const ParsedTemplate(this.data);

  final Map<String, dynamic> data;

  String get name => (data['name'] as String).trim();
  String get category => (data['templateCategory'] as String?) ?? 'receipt';
}

/// نتيجةُ فحصِ ملفٍّ: قوالبُه الصالحةُ وأخطاؤه. لا يرمي أبداً.
class TemplateFileParse {
  const TemplateFileParse({this.templates = const [], this.errors = const []});

  final List<ParsedTemplate> templates;
  final List<String> errors;
}

TemplateFileParse parseTemplateFile(String text) {
  final source = text.replaceFirst('\uFEFF', '').trim();
  if (source.isEmpty) {
    return TemplateFileParse(errors: [tr('الملف فارغ.')]);
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(source);
  } on FormatException {
    return TemplateFileParse(
      errors: [tr('الملف تالف أو ليس بصيغة JSON صالحة.')],
    );
  }

  if (decoded is List) {
    if (decoded.isEmpty) {
      return TemplateFileParse(errors: [tr('الملف لا يحتوي أيَّ قالب.')]);
    }
    final templates = <ParsedTemplate>[];
    final errors = <String>[];
    for (var i = 0; i < decoded.length; i++) {
      final one = _parseOne(decoded[i]);
      if (one.template != null) {
        templates.add(one.template!);
      } else {
        errors.add(tr('القالب رقم {p0}: {p1}', {'p0': i + 1, 'p1': one.error}));
      }
    }
    return TemplateFileParse(templates: templates, errors: errors);
  }

  final one = _parseOne(decoded);
  return one.template != null
      ? TemplateFileParse(templates: [one.template!])
      : TemplateFileParse(errors: [one.error!]);
}

({ParsedTemplate? template, String? error}) _parseOne(Object? raw) {
  if (raw is! Map) {
    return (
      template: null,
      error: tr('الملف ليس قالباً: يجب أن يحتوي كائنَ قالبٍ أو قائمةَ قوالب.'),
    );
  }
  final data = Map<String, dynamic>.from(raw);

  const markers = [
    'elements',
    'schemaVersion',
    'templateCategory',
    'paperWidth',
    'paperSize',
  ];
  if (!markers.any(data.containsKey)) {
    return (template: null, error: tr('الملف ليس ملفَّ قالبٍ من PicPos.'));
  }

  final version = data['schemaVersion'];
  if (data.containsKey('schemaVersion')) {
    if (version is! int || version < 1) {
      return (
        template: null,
        error: tr('رقمُ نسخة الملف (schemaVersion) غير صالح — الملف تالف.'),
      );
    }
    if (version > kSupportedTemplateSchemaVersion) {
      return (
        template: null,
        error: tr(
          'الملف من نسخةٍ أحدث ({p0}) ممّا يدعمه هذا البرنامج ({p1}) — حدّث البرنامج ثم أعد المحاولة.',
          {'p0': version, 'p1': kSupportedTemplateSchemaVersion},
        ),
      );
    }
  }

  final name = data['name'];
  if (name is! String || name.trim().isEmpty) {
    return (
      template: null,
      error: tr('الملف ناقص: الحقل «{p0}» مفقود.', {'p0': 'name'}),
    );
  }
  final elements = data['elements'];
  if (elements == null) {
    return (
      template: null,
      error: tr('الملف ناقص: الحقل «{p0}» مفقود.', {'p0': 'elements'}),
    );
  }
  if (elements is! List || elements.any((e) => e is! Map)) {
    return (
      template: null,
      error: tr('الملف تالف: قائمةُ العناصر (elements) غير صالحة.'),
    );
  }

  // مستورَدٌ = قالبٌ جديدٌ بلا رابطات وغيرُ افتراضيّ.
  data['bindings'] = const <Object>[];
  data['isDefault'] = false;
  return (template: ParsedTemplate(data), error: null);
}

/// يضيف « (2)» ثم « (3)»… حتى يخلو الاسمُ — المقارنةُ بلا حساسيّةٍ للحالة.
String uniqueTemplateName(String base, Iterable<String> taken) {
  final used = {for (final n in taken) n.trim().toLowerCase()};
  final clean = base.trim();
  if (!used.contains(clean.toLowerCase())) return clean;
  final stem = clean.replaceFirst(RegExp(r'\s*\(\d+\)$'), '');
  for (var n = 2; ; n++) {
    final candidate = '$stem ($n)';
    if (!used.contains(candidate.toLowerCase())) return candidate;
  }
}
