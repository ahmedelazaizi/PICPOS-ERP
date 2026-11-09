import 'dart:convert';
import 'dart:io';

import 'catalog.dart';
import 'layouts.dart';
import 'specs.dart';

const readyRoot = 'assets/invoice_templates/ready';
const readyCatalogPath = '$readyRoot/index.json';

String _designFile(PaperKit paper, StyleKit style, DocumentKit document) =>
    'ready/${paper.id}/ready_${paper.id}_${document.id}_${style.id}.json';

/// The catalog index lives beside the designs but is not a design itself, so
/// it stays out of [generatedTemplates].
String generatedCatalogIndex() => generatedCatalog(_designFile);

Map<String, String> generatedTemplates() => {
  for (final paper in papers)
    for (final style in styles)
      for (final document in documents)
        '$readyRoot/${paper.id}/ready_${paper.id}_${document.id}_${style.id}.json':
            '${const JsonEncoder.withIndent('  ').convert(salesInvoice(paper, style, document))}\n',
};

List<String> generationDifferences(Map<String, String> expected) {
  final differences = <String>[];
  for (final entry in expected.entries) {
    final file = File(entry.key);
    if (!file.existsSync() ||
        file.readAsStringSync().replaceAll('\r\n', '\n') != entry.value) {
      differences.add(entry.key);
    }
  }
  final root = Directory(readyRoot);
  if (root.existsSync()) {
    for (final file in root.listSync(recursive: true).whereType<File>()) {
      final path = file.path.replaceAll('\\', '/');
      if (path.endsWith('.json') &&
          path != readyCatalogPath &&
          !expected.containsKey(path)) {
        differences.add(path);
      }
    }
  }
  return differences;
}

List<String> catalogDifferences() {
  final file = File(readyCatalogPath);
  final current = file.existsSync()
      ? file.readAsStringSync().replaceAll('\r\n', '\n')
      : null;
  return current == generatedCatalogIndex() ? const [] : [readyCatalogPath];
}

void main(List<String> args) {
  if (args.any((arg) => arg != '--check')) {
    stderr.writeln(
      'Usage: dart run tool/ready_templates/generate.dart [--check]',
    );
    exitCode = 64;
    return;
  }
  final templates = generatedTemplates();
  final differences = [
    ...generationDifferences(templates),
    ...catalogDifferences(),
  ];
  if (args.contains('--check')) {
    for (final path in differences) {
      stderr.writeln('Generated template differs: $path');
    }
    exitCode = differences.isEmpty ? 0 : 1;
    stdout.writeln(
      'Checked ${templates.length} templates; ${differences.length} differences.',
    );
    return;
  }
  for (final entry in templates.entries) {
    if (!differences.contains(entry.key)) continue;
    final file = File(entry.key);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(entry.value);
  }
  if (catalogDifferences().isNotEmpty) {
    File(readyCatalogPath).writeAsStringSync(generatedCatalogIndex());
  }
  stdout.writeln('Generated ${templates.length} templates and the catalog.');
}
