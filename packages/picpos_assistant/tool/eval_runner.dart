// تشغيل التقييم الذهبي للمساعد (د-3). من جذر المستودع:
//   dart run packages/picpos_assistant/tool/eval_runner.dart
// أو من داخل الحزمة:
//   dart run tool/eval_runner.dart
// يحمّل assets/assistant/kb.json (من الجذر) وeval/golden_questions.jsonl،
// يطبع الجدول لكل لهجة، ويُنهي بالرمز 1 عند خرق أي عتبة قبول
// (انظر kGoldenThresholds في lib/src/golden_eval.dart)، وبـ2 عند خطأ إعداد.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:picpos_assistant/picpos_assistant.dart';

File? _find(List<String> candidates) {
  for (final c in candidates) {
    final f = File(c);
    if (f.existsSync()) return f;
  }
  return null;
}

void main(List<String> args) {
  final kb = _find([
    'assets/assistant/kb.json',
    '../../assets/assistant/kb.json',
  ]);
  final golden = _find([
    'packages/picpos_assistant/eval/golden_questions.jsonl',
    'eval/golden_questions.jsonl',
  ]);
  if (kb == null || golden == null) {
    stderr.writeln('kb.json or golden_questions.jsonl not found '
        '(run from the repository root or the package directory).');
    exit(2);
  }
  final index = KbIndex.parse(kb.readAsStringSync());
  // الأسئلة الذهبية: الملف الأساسي + كل `golden_<حزمة>.jsonl` المجاور له
  // (كل كاتب بطاقات يضيف ملفه الخاص فلا تتصادم عمليات الدمج).
  final sb = StringBuffer(golden.readAsStringSync());
  final extras = golden.parent
      .listSync()
      .whereType<File>()
      .where((f) {
    final n = f.uri.pathSegments.last;
    return n.startsWith('golden_') &&
        n.endsWith('.jsonl') &&
        n != 'golden_questions.jsonl';
  }).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final f in extras) {
    sb
      ..write('\n')
      ..write(f.readAsStringSync());
  }
  final questions = parseGolden(sb.toString());
  final report = runGolden(LocalRetrievalEngine(index), questions);
  print(report.format());
  final v = report.violations();
  if (v.isEmpty) {
    print('RESULT: PASS (all acceptance thresholds met)');
    return;
  }
  print('RESULT: FAIL');
  for (final x in v) {
    print('  - $x');
  }
  exit(1);
}
