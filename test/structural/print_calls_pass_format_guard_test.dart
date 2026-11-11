// Guard: every hand-off of a PDF to the driver in `lib/` names its page format.
//
// Without `format:` the `printing` Windows plugin builds the DEVMODE from
// `PdfPageFormat.standard` (A4, 297 mm) and draws each PDF page 1:1 on it, so
// an 80 mm roll taller than 297 mm is clipped (receipt_truncation.md). The
// templated receipt path shipped that way until 2026-11.
//
// Scans `directPrintBytes(` / `layoutBytes(` / `Printing.directPrintPdf(` /
// `Printing.layoutPdf(` calls and fails when the argument list has no
// `format:` named argument. Definitions (`Future<bool> layoutBytes(`) are not
// calls. Allowlist: path → written reason (none expected).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// path suffix → reason. Empty on purpose.
const _allow = <String, String>{};

final _call = RegExp(
  r'(?<![\w.])(?:PdfComputeHelper\.)?(?:directPrintBytes|layoutBytes)\(|'
  r'\bPrinting\.(?:directPrintPdf|layoutPdf)\(',
);

String _strip(String src) {
  final noBlock = src.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ');
  return noBlock.split('\n').map((line) {
    var i = line.indexOf('//');
    while (i > 0 && line[i - 1] == ':') {
      i = line.indexOf('//', i + 2);
    }
    return i < 0 ? line : line.substring(0, i);
  }).join('\n');
}

/// Text between the call's `(` and its matching `)`.
String _args(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (c == '(') depth++;
    if (c == ')' && --depth == 0) return s.substring(open + 1, i);
  }
  return s.substring(open + 1);
}

/// Calls without `format:` in [src]; definitions are skipped.
List<String> missingFormat(String src) {
  final s = _strip(src);
  final out = <String>[];
  for (final m in _call.allMatches(s)) {
    final lineStart = s.lastIndexOf('\n', m.start) + 1;
    final before = s.substring(lineStart, m.start);
    if (RegExp(r'(Future<\w+>|static|bool)\s+$').hasMatch(before)) continue;
    final args = _args(s, m.end - 1);
    if (!RegExp(r'\bformat\s*:').hasMatch(args)) {
      out.add(s.substring(m.start, m.end - 1));
    }
  }
  return out;
}

void main() {
  test('anchor: the scanner flags a call without format and accepts one with',
      () {
    expect(missingFormat('x = PdfComputeHelper.layoutBytes(b, name: "n");'),
        hasLength(1));
    expect(
        missingFormat('x = PdfComputeHelper.directPrintBytes(\n'
            '  printer: p, bytes: b, format: f);'),
        isEmpty);
    expect(missingFormat('static Future<bool> layoutBytes(\n  Uint8List b,'),
        isEmpty);
    expect(missingFormat('// PdfComputeHelper.layoutBytes(b)'), isEmpty);
    expect(missingFormat('await printing_pkg.Printing.layoutPdf(onLayout: f)'),
        hasLength(1));
  });

  test('every driver hand-off in lib/ passes format:', () {
    var scanned = 0;
    var calls = 0;
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      scanned++;
      final rel = f.path.replaceAll('\\', '/');
      final src = f.readAsStringSync();
      calls += _call.allMatches(_strip(src)).length;
      final bad = missingFormat(src);
      if (bad.isEmpty) continue;
      if (_allow.keys.any(rel.endsWith)) continue;
      offenders.add('$rel: ${bad.join(', ')}');
    }
    expect(scanned, greaterThan(500), reason: 'scan returned almost nothing');
    expect(calls, greaterThan(10), reason: 'call detection broke');
    expect(
      offenders,
      isEmpty,
      reason: 'print calls without `format:` (driver falls back to A4 and '
          'clips long rolls):\n  ${offenders.join('\n  ')}',
    );
  });
}
