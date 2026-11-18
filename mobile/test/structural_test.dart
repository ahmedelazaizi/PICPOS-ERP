import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final root = Directory.current;
  final lib = Directory('${root.path}${Platform.pathSeparator}lib');
  final dartFiles = lib
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'));

  test('app_controller.dart stays at or below its frozen size baseline', () {
    final file = File('${root.path}${Platform.pathSeparator}lib${Platform.pathSeparator}state${Platform.pathSeparator}app_controller.dart');
    expect(file.lengthSync(), lessThanOrEqualTo(35880));
  });

  test('UI uses theme colors and readable font sizes', () {
    for (final file in dartFiles) {
      final text = file.readAsStringSync();
      if (file.path.contains('${Platform.pathSeparator}test${Platform.pathSeparator}')) continue;
      final themeFile = file.path.contains('${Platform.pathSeparator}theme${Platform.pathSeparator}');
      if (!themeFile) {
        expect(text, isNot(contains('Colors.')), reason: '${file.path}: use theme color roles instead of Colors.*');
        for (final line in text.split('\n')) {
          if (RegExp(r'\bColor\s*\(\s*0x[0-9a-fA-F]+\s*\)').hasMatch(line)) {
            expect(line, contains('// dark-ok:'), reason: '${file.path}: direct colors belong in the theme');
          }
        }
      }
      expect(RegExp(r'fontSize\s*:\s*(?:[0-9]|1[01])(?:\.\d+)?\b').hasMatch(text), isFalse,
          reason: '${file.path}: font sizes must be at least 12');
    }
  });
}
