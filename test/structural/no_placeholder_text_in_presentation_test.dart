// CON-Z (الدفعة 4/8): لا يظهر نصُّ «قريباً» أو «قيد الإنشاء» داخل `tr('…')` في
// `lib/presentation/**` إلا بقائمة استثناءاتٍ صريحةٍ مبرَّرة. نصٌّ كهذا يعد
// المستخدمَ بما لا يوجد؛ فإمّا يُنفَّذ المدخل أو يُحذف فرعُه.
//
// الاستثناءُ يُقيَّد بالملف **والنصِّ الحرفيّ** معاً، فلا يمرّر نصٌّ جديدٌ في
// ملفٍّ مستثنى.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `ملف ← {النصُّ الحرفيّ ← سببُ بقائه}`.
const Map<String, Map<String, String>> _allowed = {
  'lib/presentation/hr_picpos/screens/ef_documents_tab.dart': {
    'ينتهي قريباً': 'وصفُ حالةِ مستندٍ قارب انتهاءَ صلاحيته («expiring soon»)، '
        'لا وعدٌ بميزةٍ مؤجَّلة.',
  },
};

final _placeholder = RegExp(r'قريباً|قريبا|قيد الإنشاء|قيد الانشاء');
final _trLiteral = RegExp(r'''\btr\(\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")''');

String _norm(String s) => s.replaceAll('\\', '/');

void main() {
  test('لا «قريباً»/«قيد الإنشاء» في tr() داخل presentation إلا باستثناءٍ مبرَّر', () {
    final offenders = <String>[];
    final used = <String, Set<String>>{};
    for (final f in Directory('lib/presentation')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final path = _norm(f.path);
      final src = f.readAsStringSync();
      for (final m in _trLiteral.allMatches(src)) {
        final text = m.group(1) ?? m.group(2) ?? '';
        if (!_placeholder.hasMatch(text)) continue;
        if (_allowed[path]?.containsKey(text) == true) {
          used.putIfAbsent(path, () => <String>{}).add(text);
          continue;
        }
        final line = src.substring(0, m.start).split('\n').length;
        offenders.add('$path:$line  tr(\'$text\')');
      }
    }
    expect(offenders, isEmpty,
        reason: 'نصٌّ مؤقتٌ ظاهر للمستخدم: نفِّذه أو احذف فرعَه، أو أضِفه إلى '
            'قائمة الاستثناءات بسببٍ صريح:\n${offenders.join('\n')}');

    // استثناءٌ بلا استعمالٍ يُحذف (لا قائمةَ تتضخّم بما لم يعد موجوداً).
    for (final e in _allowed.entries) {
      for (final text in e.value.keys) {
        expect(used[e.key]?.contains(text), isTrue,
            reason: 'استثناءٌ قديم لا يطابق شيئاً: ${e.key} «$text»');
      }
    }
  });

  test('الكاشفُ يرى ما يلزمه (فلا يمرّ صامتاً)', () {
    for (final sample in [
      "Text(tr('قريباً'))",
      "tr('قيد الإنشاء')",
      "tr(\"هذه الميزة قريباً\")",
    ]) {
      final m = _trLiteral.firstMatch(sample);
      expect(m, isNotNull, reason: sample);
      expect(_placeholder.hasMatch(m!.group(1) ?? m.group(2) ?? ''), isTrue,
          reason: sample);
    }
    expect(_trLiteral.firstMatch("tr('حفظ')"), isNotNull);
    expect(_placeholder.hasMatch('حفظ'), isFalse);
  });
}
