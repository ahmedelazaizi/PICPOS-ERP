// export → import is lossless for every template the app ships, and the
// editor's save is stable: opening a template, saving it unchanged and opening
// it again gives the same model and the same paper.
//
// Sources: the Dart-seeded templates (legacy v1 flow layout) and every JSON
// file under assets/invoice_templates (legacy seeds, ready/** designs).
//
// Bug this guards: the layout writer stored alignment mirrored (`start` →
// 'right') while both readers take 'left' as start, so a «حفظ باسم» copy came
// back mirrored; and it stored the printable thermal width as the paper width,
// so the paper shrank 8 mm per save.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/invoice_templates_repository_impl.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

import '../helpers/template_snapshot.dart';

const _assetDir = 'assets/invoice_templates';

List<File> _assetFiles() =>
    Directory(_assetDir)
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .where(
          (f) => !f.path.replaceAll('\\', '/').endsWith('ready/index.json'),
        )
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

Future<bool> _isLabel(AppDatabase db, int id) async =>
    (await db.getTemplateById(id))!.templateCategory == 'barcode';

/// Differences between a template and its export→import copy, by stage.
Future<List<String>> _roundTripDiffs(AppDatabase db, int original) async {
  final copy = await db.importTemplateFromJson(
    await db.exportTemplateToJson(original),
  );
  final diffs = <String>[];
  void add(String stage, Object? a, Object? b) =>
      diffs.addAll(diffTrees(a, b).map((d) => '$stage $d'));

  add(
    'persisted',
    await persistedSnapshot(db, original, includeIsDefault: false),
    await persistedSnapshot(db, copy, includeIsDefault: false),
  );
  add(
    'editor',
    await editorSnapshot(db, original),
    await editorSnapshot(db, copy),
  );
  add(
    'persisted-after-open',
    await persistedSnapshot(db, original, includeIsDefault: false),
    await persistedSnapshot(db, copy, includeIsDefault: false),
  );
  if (!await _isLabel(db, original)) {
    final a = await renderedFingerprint(db, original);
    final b = await renderedFingerprint(db, copy);
    if (a != b) diffs.add('render fingerprint differs');
  }
  return diffs;
}

/// What the editor does on «حفظ باسم»: open, then write the model into a copy.
/// The copy must open and print exactly like the original.
Future<List<String>> _editorSaveDiffs(AppDatabase db, int original) async {
  final repo = InvoiceTemplatesRepositoryImpl(db);
  await repo.migrateTemplateLayout(original);
  final data = (await db.getTemplateWithData(original))!;
  final doc = TemplateRenderPipeline.buildDocument(
    template: data.template,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(
      data.elements,
    ),
    tableSettings: data.tableSettings,
  );
  final copy = await db.importTemplateFromJson(
    await db.exportTemplateToJson(original),
  );
  await repo.saveTemplateLayout(templateId: copy, document: doc);

  final diffs = diffTrees(
    documentDump(doc),
    await editorSnapshot(db, copy),
  ).map((d) => 'reopened $d').toList();
  if (!await _isLabel(db, original)) {
    final a = await renderedFingerprint(db, original);
    final b = await renderedFingerprint(db, copy);
    if (a != b) diffs.add('saved copy prints differently');
  }
  return diffs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  test('the asset set is the one this test covers', () {
    expect(_assetFiles().length, 67);
  });

  test('seeded templates survive export → import and editor save', () async {
    await db.seedDefaultTemplates();
    final ids = [for (final t in await db.getAllTemplates()) t.id];
    expect(ids, isNotEmpty);

    final report = <String, List<String>>{};
    for (final id in ids) {
      final name = (await db.getTemplateById(id))!.name;
      final diffs = [
        ...await _roundTripDiffs(db, id),
        ...await _editorSaveDiffs(db, id),
      ];
      if (diffs.isNotEmpty) report['seed:$name'] = diffs;
    }
    expect(report, isEmpty);
  });

  for (final file in _assetFiles()) {
    final label = file.path
        .replaceAll('\\', '/')
        .split('invoice_templates/')
        .last;
    test('$label survives export → import and editor save', () async {
      final id = await db.importTemplateFromJson(await file.readAsString());
      expect(await _roundTripDiffs(db, id), isEmpty, reason: 'export/import');
      expect(await _editorSaveDiffs(db, id), isEmpty, reason: 'editor save');
    });
  }

  test('the guard detects a mirrored alignment', () async {
    final id = await db.importTemplateFromJson(
      await File('$_assetDir/a4_commercial.json').readAsString(),
    );
    final before = await editorSnapshot(db, id);
    final els = await db.getTemplateElements(id);
    final target = els.firstWhere(
      (e) => e.textAlign == 'left' || e.textAlign == 'right',
    );
    await db.customStatement(
      'UPDATE invoice_template_elements SET text_align = ? WHERE id = ?',
      [target.textAlign == 'left' ? 'right' : 'left', target.id],
    );
    expect(diffTrees(before, await editorSnapshot(db, id)), isNotEmpty);
  });
}
