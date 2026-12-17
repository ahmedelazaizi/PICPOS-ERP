import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('billing network access is confined to guarded services', () {
    const allowed = {
      'lib/services/e_invoicing/jofotara_service.dart',
      'lib/services/e_invoicing/eta_service.dart',
    };
    final network = RegExp(r'\b(?:http\.(?:post|get)|(?:http\.)?Client\s*\(|HttpClient\b|Dio\s*\()');
    final domain = RegExp(r'(?:jofotara\.gov\.jo|eta\.gov\.eg)');
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll('\\', '/');
      final source = entity.readAsStringSync();
      if (!allowed.contains(path) && domain.hasMatch(source)) {
        expect(network.hasMatch(source), isFalse, reason: path);
      }
    }
    for (final path in allowed) {
      final source = File(path).readAsStringSync();
      expect(source, contains('allowNetwork'), reason: path);
      expect(source, contains('EInvoiceTransmissionBlocked'), reason: path);
      expect(source, contains('_guardNetwork'), reason: path);
      final calls = RegExp(r'_httpClient\.(?:post|get|put)\s*\(').allMatches(source);
      expect(calls, isNotEmpty, reason: path);
      for (final call in calls) {
        final prefix = source.substring(0, call.start);
        expect(RegExp(r'await _guardNetwork\(\);\s*final response = await $').hasMatch(prefix),
            isTrue, reason: '$path: request without adjacent guard');
      }
    }
  });
}
