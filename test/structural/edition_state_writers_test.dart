// Edition gate B-1b guard: the entitlement is derived only from the verified
// key / build flavour, in memory. Nobody else may assign it, and it must never
// become a `settings` row (an editable setting would be a new bypass).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final dartFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  String norm(String p) => p.replaceAll('\\', '/');

  test('EditionState.current is assigned only by licence + trial bootstrap', () {
    final allowed = {
      'lib/services/license_service.dart',
      'lib/services/trial_bootstrap.dart',
    };
    final offenders = <String>[];
    final assign = RegExp(r'EditionState\.current\s*=(?!=)');
    for (final f in dartFiles) {
      if (assign.hasMatch(f.readAsStringSync()) &&
          !allowed.contains(norm(f.path))) {
        offenders.add(norm(f.path));
      }
    }
    expect(offenders, isEmpty);
  });

  test('both allowed writers really assign it (wiring present)', () {
    for (final p in [
      'lib/services/license_service.dart',
      'lib/services/trial_bootstrap.dart',
    ]) {
      expect(File(p).readAsStringSync(), contains('EditionState.current ='),
          reason: p);
    }
  });

  test('edition is never persisted to / read from settings', () {
    final settingKey = RegExp(
        r'''['"](license_edition|edition|entitlement|edition_state)['"]''');
    final offenders = <String>[];
    for (final f in dartFiles) {
      final path = norm(f.path);
      if (path.startsWith('lib/core/edition/')) continue;
      final text = f.readAsStringSync();
      final usesSettings = RegExp(
              r'(getSetting\w*|setSetting|saveSettings?|\.get)\(\s*' +
                  settingKey.pattern)
          .hasMatch(text);
      if (usesSettings) offenders.add(path);
    }
    expect(offenders, isEmpty);
  });
}
