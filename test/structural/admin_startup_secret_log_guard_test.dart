import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('admin startup diagnostics do not interpolate secret material', () {
    for (final path in [
      'lib/data/database/database_startup.dart',
      'lib/main.dart',
    ]) {
      final source = File(path).readAsStringSync();
      final start = path.endsWith('main.dart')
          ? source.indexOf('Future<void> _bootTimeAdminHeal')
          : source.indexOf('--- Admin Password Integrity Check:');
      final end = path.endsWith('main.dart')
          ? source.indexOf('Future<void> _resetAdminPasswordToDefault', start)
          : source.indexOf('// Step 5: Ensure an open fiscal year', start);
      expect(start, greaterThanOrEqualTo(0), reason: path);
      expect(end, greaterThan(start), reason: path);
      final diagnostic = source.substring(start, end);
      expect(diagnostic, isNot(contains('substring(0,')), reason: path);
      final rawSecret = RegExp(r'\$\{\s*(?:storedSalt|storedHash|rbSalt|rbHash|salt|hash|s2|h2)\s*(?:\}|\.(?!(?:length|isEmpty|isNotEmpty)\b))|\$(?:storedSalt|storedHash|rbSalt|rbHash|salt|hash|s2|h2)\b');
      expect(rawSecret.hasMatch(r'${salt}'), isTrue);
      expect(rawSecret.hasMatch(r'${rbHash.substring(0, 8)}'), isTrue);
      expect(rawSecret.hasMatch(r'${salt.length}'), isFalse);
      expect(rawSecret.hasMatch(diagnostic), isFalse, reason: path);
    }
  });
}
