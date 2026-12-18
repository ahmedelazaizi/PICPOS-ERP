// CON-AD guard: no screen shows a caught error as raw text. Inside `Text(` and
// `SnackBar(` a thrown object or its `.code` must go through the string table
// (S.errorText / a mapped key), never `'$error'`, `'$e'` or `error.code`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What we refuse inside a Text/SnackBar span.
final _raw = RegExp(
  r'\$(e|err|error|ex|exception|_error|_err)\b' // '$error'
  r'|\$\{\s*(e|err|error|ex|exception|_error|_err)\s*(\}|\.(code|message|toString))' // '${e.code}'
  r'|\$\{(_\w+\.)?_?error!?\}' // '${_error}', '${_c.error}'
  r'|\bText\(\s*(e|err|error|ex)\.(code|message)\b', // Text(error.code)
);

/// Reasoned exceptions: `relative/path.dart` -> why showing it is legitimate.
/// Empty for this app: nothing raw is shown.
const _allowed = <String, String>{};

final _open = RegExp(r'\b(Text|SnackBar)\(');

/// The text of each `Text(…)` / `SnackBar(…)` call, with its 1-based line.
Iterable<(int, String)> _spans(String src) sync* {
  for (final m in _open.allMatches(src)) {
    var depth = 0;
    var end = m.end - 1;
    for (; end < src.length && end < m.start + 700; end++) {
      final c = src.codeUnitAt(end);
      if (c == 0x28) depth++;
      if (c == 0x29 && --depth == 0) break;
    }
    yield ('\n'.allMatches(src.substring(0, m.start)).length + 1, src.substring(m.start, end));
  }
}

void main() {
  test('no Text/SnackBar in lib/ shows a raw error (\$error, \$e, error.code)', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') || _allowed.containsKey(path)) continue;
      for (final (line, span) in _spans(f.readAsStringSync())) {
        if (_raw.hasMatch(span)) offenders.add('$path:$line  ${span.split('\n').first.trim()}');
      }
    }
    expect(offenders, isEmpty, reason: 'route the error through the string table:\n${offenders.join('\n')}');
  });

  test('the scanner itself catches the three raw forms', () {
    for (final bad in [
      "Text('\$error')",
      "SnackBar(content: Text('x: \$e'))",
      "Text('\${t('requestFailed')}: \${_error}')",
      'Text(error.code)',
      "Text('\${_c.error}')",
    ]) {
      expect(_spans(bad).any((s) => _raw.hasMatch(s.$2)), isTrue, reason: bad);
    }
    expect(_spans("Text('\${S.errorText(context, _error!)}')").any((s) => _raw.hasMatch(s.$2)), isFalse);
  });
}
