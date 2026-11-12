import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// يمنع استعمال عائلات GoogleFonts غير المحزومة في الأصول (allowRuntimeFetching
/// مُعطَّل في main.dart فيرمي استثناءً عند الطباعة/الإقفال).
void main() {
  test('لا GoogleFonts.<family> غير محزومة في lib/', () {
    final bundled = <String>{'cairo', 'config'};
    final fontsDir = Directory('assets/fonts');
    expect(fontsDir.existsSync(), isTrue);
    expect(File('assets/fonts/Cairo-Regular.ttf').existsSync(), isTrue);
    final re = RegExp(r'(?<!Pdf)GoogleFonts\.(\w+)');
    final bad = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final lines = e.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final m in re.allMatches(lines[i])) {
          if (!bundled.contains(m.group(1))) {
            bad.add('${e.path}:${i + 1}: ${m.group(0)}');
          }
        }
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('monoTextStyle محلي: Consolas + بدائل + أرقام جدولية', () {
    final src =
        File('lib/core/theme/mono_text_style.dart').readAsStringSync();
    expect(src, contains("'Consolas'"));
    expect(src, contains('tabularFigures'));
    expect(src, isNot(contains('google_fonts')));
  });
}