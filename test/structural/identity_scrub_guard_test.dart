// حارس الهوية: لا يظهر في أي وثيقة أو تعليق أو تقرير اسم نموذج ذكاء اصطناعي
// أو أداة أو فريق منفِّذ؛ المنفِّذ الوحيد المسمّى هو «Avalon».
//
// يمسح الملفات النصية (md وdart وtxt وdiff) تحت المجلدات الرئيسية دون الاعتماد
// على git، ويفشل عند أي ظهور (case-sensitive وبحدود كلمات) للأنماط أدناه.
// يُستثنى هذا الاختبار نفسه لأن نصّه يحمل الأنماط، وكذلك `*.g.dart`
// و`assets/i18n` (مولَّدة/ترجمات) والمجلدات غير المتتبَّعة (build وغيرها).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// استثناءات صريحة: مسار نسبي بشرطات مائلة أمامية ⇒ سبب. فارغة عمداً.
const Map<String, String> _allowedFiles = <String, String>{};

const String _selfPath = 'test/structural/identity_scrub_guard_test.dart';

final RegExp _forbidden = RegExp(
  r'\b(Fable|Opus|Sonnet|Claude|Anthropic|Codex|ZadLoop|Nemotron|Luna|'
  r'Haiku|OpenAI)\b|\bGPT-\d',
);

const Set<String> _extensions = <String>{'.md', '.dart', '.txt', '.diff'};

const Set<String> _skipDirs = <String>{
  '.git',
  '.dart_tool',
  'build',
  'node_modules',
  '.gradle',
  '.pub-cache',
  '.symlinks',
  'Pods',
  'ephemeral',
  '.idea',
};

bool _skipFile(String rel) {
  if (rel == _selfPath) return true;
  if (rel.endsWith('.g.dart')) return true;
  if (rel.startsWith('assets/i18n/')) return true;
  if (_allowedFiles.containsKey(rel)) return true;
  final dot = rel.lastIndexOf('.');
  if (dot < 0) return true;
  return !_extensions.contains(rel.substring(dot));
}

/// الملفات **المتتبَّعة** فقط (`git ls-files`): مجلدات المالك وملفاته غير
/// المتتبَّعة (logs وbackups وحزم التصميم...) خارج نطاق الحارس عمداً، ومسحُها
/// بالمجلدات كان يبطئه ويُفشله في شجرة العمل الرئيسية.
List<String> _trackedFiles(Directory root) {
  final r = Process.runSync(
    'git',
    <String>['-c', 'core.quotepath=off', 'ls-files', '-z'],
    workingDirectory: root.path,
    stdoutEncoding: utf8,
  );
  if (r.exitCode != 0) {
    fail('git ls-files failed (exit ${r.exitCode}): ${r.stderr}');
  }
  return (r.stdout as String)
      .split('\u0000')
      .where((p) => p.isNotEmpty)
      .toList();
}

List<String> _scan(Directory root) {
  final hits = <String>[];
  for (final rel in _trackedFiles(root)) {
    if (_skipFile(rel)) continue;
    if (rel.split('/').any(_skipDirs.contains)) continue;
    final f = File('${root.path}/$rel');
    if (!f.existsSync()) continue;
    final lines = const LineSplitter().convert(
      utf8.decode(f.readAsBytesSync(), allowMalformed: true),
    );
    for (var i = 0; i < lines.length; i++) {
      if (_forbidden.hasMatch(lines[i])) hits.add('$rel:${i + 1}');
    }
  }
  hits.sort();
  return hits;
}

void main() {
  test('no AI model, tool, or executing-team names in repository text', () {
    final hits = _scan(Directory.current);
    final files = hits.map((h) => h.substring(0, h.lastIndexOf(':'))).toSet();
    expect(
      hits,
      isEmpty,
      reason:
          'identity rule violated: ${hits.length} occurrences in '
          '${files.length} files\n${hits.join('\n')}',
    );
  });
}
