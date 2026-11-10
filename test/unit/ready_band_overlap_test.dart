import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/editor_sample_values.dart';
import 'package:picpos_erp/domain/printing/print_test_scenarios.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

import '../helpers/band_overlap.dart';

/// Value sets a design is judged against: the editor's sample, the sample
/// without customer / notes / discount, and the worst case where every field
/// the design reads has a non-zero value (every `x > 0` row shows).
List<Map<String, String>> _valueSets(TemplateDocument doc) {
  final scenarios = buildPrintScenarios();
  final sets = <Map<String, String>>[
    for (final id in const ['normal', 'empty'])
      withSamplePaymentSplit(
        TemplateRenderPipeline.buildValues(
          doc,
          scenarios.firstWhere((s) => s.id == id).payload,
        ),
        scenarios.firstWhere((s) => s.id == id).payload,
      ),
  ];
  // Condition dependencies keep their real value (`sales_invoice_footer_note`
  // is not a content key: dropping it would make the engine "show on doubt").
  sets.add({
    ...TemplateRenderPipeline.buildValues(doc, scenarios.first.payload),
    for (final band in doc.bands)
      for (final el in band.elements)
        if (el.contentKey.isNotEmpty) el.contentKey: '123',
  });
  return sets;
}

Future<TemplateDocument> _load(AppDatabase db, int id) async {
  final stored = (await db.getTemplateWithData(id))!;
  return TemplateRenderPipeline.buildDocument(
    template: stored.template,
    orderedElements: stored.elements,
    tableSettings: stored.tableSettings,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every shipped design (seeds + ready catalog): no two printed boxes '
      'overlap inside a band', () async {
    final db = AppDatabase.forTesting();
    try {
      final files = Directory('assets/invoice_templates')
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (f) => f.path.endsWith('.json') && !f.path.endsWith('index.json'),
          )
          .toList();
      expect(files.length, greaterThanOrEqualTo(60));
      final problems = <String>[];
      var documentsWithElements = 0;
      for (final file in files) {
        final id = await db.importTemplateFromJson(await file.readAsString());
        final doc = await _load(db, id);
        if (doc.bands.any((b) => b.elements.isNotEmpty)) {
          documentsWithElements++;
        }
        for (final values in _valueSets(doc)) {
          problems.addAll(
            bandOverlaps(doc, values).map((p) => '${file.path}: $p'),
          );
        }
      }
      expect(documentsWithElements, files.length);
      expect(problems.toSet().toList(), isEmpty);
    } finally {
      await db.close();
    }
  });
}
