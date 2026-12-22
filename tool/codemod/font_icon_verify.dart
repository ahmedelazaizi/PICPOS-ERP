// Equivalence checker for the font/icon codemod. For every modified file it
// rewrites FontScale.* / IconScale.* back to their numeric values in both the
// committed version (`git show <base>:<path>`) and the working copy, drops the
// type_scale import line and requires the two texts to be identical.
// The constant values are read from the source files, not from the codemod.
//
// Usage: dart run tool/codemod/font_icon_verify.dart [--base=HEAD]
import 'dart:convert';
import 'dart:io';

Map<String, String> _constants(String source, String className) {
  final block = RegExp('abstract final class $className \\{(.*?)\\n\\}',
          dotAll: true)
      .firstMatch(source)!
      .group(1)!;
  final out = <String, String>{};
  for (final m in RegExp(r'static const double (\w+) = ([^;]+);')
      .allMatches(block)) {
    out[m.group(1)!] = m.group(2)!.trim();
  }
  return out;
}

String _num(String v) => v.endsWith('.0') ? v.substring(0, v.length - 2) : v;

void main(List<String> args) {
  final base = args
      .firstWhere((a) => a.startsWith('--base='), orElse: () => '--base=HEAD')
      .substring('--base='.length);
  final scale = File('lib/core/design_system/type_scale.dart')
      .readAsStringSync();
  final spacing = File('lib/core/design_system/spacing.dart')
      .readAsStringSync();
  final iconSizes = _constants(spacing, 'IconSizes');
  final font = _constants(scale, 'FontScale');
  final icon = _constants(scale, 'IconScale');
  final values = <String, String>{};
  font.forEach((k, v) => values['FontScale.$k'] = _num(v));
  icon.forEach((k, v) {
    final ref = RegExp(r'^IconSizes\.(\w+)$').firstMatch(v);
    values['IconScale.$k'] = _num(ref == null ? v : iconSizes[ref.group(1)!]!);
  });

  final constRe = RegExp(r'\b(?:FontScale|IconScale)\.\w+\b');
  final groupImportRe = RegExp(r"\n\nimport '[^']*type_scale\.dart';\n");
  final importRe = RegExp(r"^import '[^']*type_scale\.dart';\n", multiLine: true);
  final decimalRe = RegExp(r'\b(\d+)\.0\b');

  String normalize(String text, {required bool group}) {
    var t = text.replaceAll('\r\n', '\n');
    t = group
        ? t.replaceAll(groupImportRe, '\n')
        : t.replaceAll(importRe, '');
    t = t.replaceAllMapped(constRe, (m) => values[m.group(0)] ?? m.group(0)!);
    t = t.replaceAllMapped(decimalRe, (m) => m.group(1)!);
    return t;
  }

  final names = (Process.runSync('git', ['diff', '--name-only', base, '--', 'lib'])
          .stdout as String)
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.endsWith('.dart'))
      .toList();
  var same = 0;
  final bad = <String>[];
  for (final path in names) {
    final show = Process.runSync('git', ['show', '$base:$path'],
        stdoutEncoding: null);
    if (show.exitCode != 0) {
      bad.add('$path: not in $base');
      continue;
    }
    final originalText =
        utf8.decode(show.stdout as List<int>, allowMalformed: true);
    final currentText =
        utf8.decode(File(path).readAsBytesSync(), allowMalformed: true);
    // The inserted import is either a single line or a new group (the line
    // plus one blank line); the text must match exactly under one of them.
    if (normalize(originalText, group: false) ==
            normalize(currentText, group: false) ||
        normalize(originalText, group: true) ==
            normalize(currentText, group: true)) {
      same++;
    } else {
      bad.add('$path: differs after normalisation');
    }
  }
  stdout.writeln('checked=${names.length} identical=$same different=${bad.length}');
  for (final b in bad) {
    stdout.writeln('MISMATCH $b');
  }
  exit(bad.isEmpty ? 0 : 1);
}
