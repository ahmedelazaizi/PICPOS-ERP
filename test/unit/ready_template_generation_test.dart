import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/ready_templates/generate.dart' as generator;

void main() {
  test('generator --check accepts every committed ready template', () {
    expect(generator.generatedTemplates().length, 20);
    expect(generator.generatedNewTemplates().length, 22);
    expect(generator.generatedAllTemplates().length, 42);
    generator.main(['--check']);
    expect(exitCode, 0);
  });

  test('check reports changed JSON without overwriting the committed file', () {
    final templates = generator.generatedAllTemplates();
    final path = templates.keys.first;
    final original = File(path).readAsStringSync();
    templates[path] = '${templates[path]}changed';
    expect(generator.generationDifferences(templates), [path]);
    expect(File(path).readAsStringSync(), original);
  });
}
