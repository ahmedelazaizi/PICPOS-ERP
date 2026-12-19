import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only activation policy constructs transmit permits', () {
    final constructor = RegExp(r'\b(?:new\s+|const\s+)?JoTransmitPermit\s*(?:\.\s*\w+)?\s*\(');
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final path = file.path.replaceAll('\\', '/');
      if (!path.endsWith('.dart') ||
          path == 'lib/services/e_invoicing/jofotara/jo_activation_policy.dart') {
        continue;
      }
      if (constructor.hasMatch(file.readAsStringSync())) offenders.add(path);
    }
    expect(offenders, isEmpty);
  });
}
