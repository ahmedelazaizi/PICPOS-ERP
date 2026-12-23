// SPLIT-2 text-equivalence proof (run from the lane root:
//   dart .agents/qa/split2_verify.dart).
// For every modified lib/*.dart file: take HEAD, cut out the lines that now
// live in its `_widgets` / `_sections` part, and require the rest to equal the
// working copy line for line. FontScale/IconScale are turned back into numbers
// (values read from the design-system sources); `import ...type_scale.dart`,
// `part`, `part of`, the new extension wrapper and blank lines are ignored.
import 'dart:convert';
import 'dart:io';

Map<String, String> constants(String source, String cls) {
  final block =
      RegExp('abstract final class $cls \\{(.*?)\\n\\}', dotAll: true)
          .firstMatch(source.replaceAll('\r\n', '\n'))!
          .group(1)!;
  return {
    for (final m in RegExp(r'static const double (\w+) = ([^;]+);')
        .allMatches(block))
      m.group(1)!: m.group(2)!.trim()
  };
}

List<String> git(List<String> args) {
  final r = Process.runSync('git', args, stdoutEncoding: utf8);
  return (r.stdout as String).split('\n').where((l) => l.isNotEmpty).toList();
}

void main() {
  final scale =
      File('lib/core/design_system/type_scale.dart').readAsStringSync();
  final spacing =
      File('lib/core/design_system/spacing.dart').readAsStringSync();
  final sizes = constants(spacing, 'IconSizes');
  final values = <String, String>{};
  String num_(String v) =>
      v.endsWith('.0') ? v.substring(0, v.length - 2) : v;
  constants(scale, 'FontScale')
      .forEach((k, v) => values['FontScale.$k'] = num_(v));
  constants(scale, 'IconScale').forEach((k, v) {
    final ref = RegExp(r'^IconSizes\.(\w+)$').firstMatch(v);
    values['IconScale.$k'] = num_(ref == null ? v : sizes[ref.group(1)!]!);
  });

  final skipRe = RegExp(
      r"^(import '[^']*type_scale\.dart';|part '[^']*';|part of '[^']*';)$");
  List<String> norm(String text) => text
      .replaceAll('\r\n', '\n')
      .replaceAllMapped(RegExp(r'\b(?:FontScale|IconScale)\.\w+\b'),
          (m) => values[m.group(0)] ?? m.group(0)!)
      .replaceAllMapped(RegExp(r'\b(\d+)\.0\b'), (m) => m.group(1)!)
      .split('\n')
      .where((l) => l.trim().isNotEmpty && !skipRe.hasMatch(l))
      .toList();

  final modified = git(['diff', '--name-only', 'HEAD', '--', 'lib']);
  final added = git(['ls-files', '--others', '--exclude-standard', '--', 'lib']);
  final usedParts = <String>{};
  var ok = 0, moved = 0;
  final bad = <String>[];
  for (final path in modified) {
    final head = norm(git(['show', 'HEAD:$path']).isEmpty
        ? ''
        : Process.runSync('git', ['show', 'HEAD:$path'], stdoutEncoding: utf8)
            .stdout as String);
    final now = norm(File(path).readAsStringSync());
    final consumed = List<bool>.filled(head.length, false);
    final part = added.where((a) =>
        a == path.replaceAll('.dart', '_widgets.dart') ||
        a == path.replaceAll('.dart', '_sections.dart'));
    var failed = false;
    for (final p in part) {
      usedParts.add(p);
      final body = norm(File(p).readAsStringSync());
      final wrapper = RegExp(r'^extension _\w+X\d* on .* \{$');
      final w = body.indexWhere(wrapper.hasMatch);
      if (w >= 0) {
        body.removeAt(w);
        if (body.isEmpty || body.last != '}') {
          failed = true;
        } else {
          body.removeLast();
        }
      }
      var i = 0;
      while (i < body.length) {
        var best = 0, at = -1;
        for (var h = 0; h < head.length; h++) {
          var n = 0;
          while (i + n < body.length &&
              h + n < head.length &&
              !consumed[h + n] &&
              head[h + n] == body[i + n]) {
            n++;
          }
          if (n > best) {
            best = n;
            at = h;
          }
        }
        if (best == 0) {
          failed = true;
          stdout.writeln('  not in HEAD: ${body[i]}');
          break;
        }
        for (var n = 0; n < best; n++) {
          consumed[at + n] = true;
        }
        i += best;
        moved += best;
      }
    }
    final rest = [
      for (var h = 0; h < head.length; h++)
        if (!consumed[h]) head[h]
    ];
    if (!failed && rest.join('\n') == now.join('\n')) {
      ok++;
    } else {
      var k = 0;
      while (k < rest.length && k < now.length && rest[k] == now[k]) {
        k++;
      }
      bad.add('$path: first difference at normalised line $k '
          'HEAD=<${k < rest.length ? rest[k] : ''}> '
          'NOW=<${k < now.length ? now[k] : ''}>');
    }
  }
  for (final a in added.where((a) => !usedParts.contains(a))) {
    bad.add('$a: new file without a matching source');
  }
  stdout.writeln('modified=${modified.length} identical=$ok '
      'newParts=${usedParts.length} movedLines=$moved different=${bad.length}');
  bad.forEach((b) => stdout.writeln('MISMATCH $b'));
  exit(bad.isEmpty ? 0 : 1);
}
