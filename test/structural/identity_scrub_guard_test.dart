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

String _rel(String root, String path) {
  var p = path.replaceAll('\\', '/');
  final r = root.replaceAll('\\', '/');
  if (p.startsWith(r)) p = p.substring(r.length);
  while (p.startsWith('/')) {
    p = p.substring(1);
  }
  return p;
}

bool _skipFile(String rel) {
  if (rel == _selfPath) return true;
  if (rel.endsWith('.g.dart')) return true;
  if (rel.startsWith('assets/i18n/')) return true;
  if (_allowedFiles.containsKey(rel)) return true;
  final dot = rel.lastIndexOf('.');
  if (dot < 0) return true;
  return !_extensions.contains(rel.substring(dot));
}

List<String> _scan(Directory root) {
  final hits = <String>[];
  final stack = <Directory>[root];
  while (stack.isNotEmpty) {
    final dir = stack.removeLast();
    for (final e in dir.listSync(followLinks: false)) {
      final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (e is Directory) {
        if (!_skipDirs.contains(name)) stack.add(e);
      } else if (e is File) {
        final rel = _rel(root.path, e.path);
        if (_skipFile(rel)) continue;
        final lines = const LineSplitter().convert(
          utf8.decode(e.readAsBytesSync(), allowMalformed: true),
        );
        for (var i = 0; i < lines.length; i++) {
          if (_forbidden.hasMatch(lines[i])) hits.add('$rel:${i + 1}');
        }
      }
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
