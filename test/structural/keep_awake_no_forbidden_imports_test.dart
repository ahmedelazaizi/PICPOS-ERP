import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keep-awake files use only dart:ffi, no win32/wakelock packages', () {
    final files = Directory('lib/services/power')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    expect(files, isNotEmpty);
    for (final f in files) {
      final imports = f
          .readAsLinesSync()
          .where((l) => l.trimLeft().startsWith('import ') || l.trimLeft().startsWith('export '))
          .join('\n');
      expect(imports.contains('win32'), isFalse, reason: f.path);
      expect(imports.contains('wakelock'), isFalse, reason: f.path);
    }
    final main = File('lib/services/power/keep_awake_service.dart');
    expect(main.existsSync(), isTrue);
  });
}