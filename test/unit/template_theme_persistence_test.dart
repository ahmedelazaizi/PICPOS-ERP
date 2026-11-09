// The theme travels with the template: gallery install with a colour, the
// editor's save, and export/import, all through `columnsJson.theme` (no schema
// change).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_catalog.dart';
import 'package:picpos_erp/data/database/ready_catalog_deployment.dart';
import 'package:picpos_erp/data/repositories/template_layout_writer.dart';
import 'package:picpos_erp/domain/models/ready_gallery.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_theme_resolver.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

Future<String> _disk(String f) =>
    File('assets/invoice_templates/$f').readAsString();

Future<ReadyCatalogEntry> _entry(String id) async => parseReadyCatalog(
  await _disk(kReadyCatalogFile),
).singleWhere((e) => e.id == id);

Future<TemplateDocument> _document(AppDatabase db, int id) async {
  final d = (await db.getTemplateWithData(id))!;
  return TemplateRenderPipeline.buildDocument(
    template: d.template,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(d.elements),
    tableSettings: d.tableSettings,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.customStatement('DELETE FROM template_bindings');
    for (final t in await db.getAllTemplates()) {
      await db.deleteTemplate(t.id);
    }
    await db.setSetting(kReadyTemplatesInstalledKey, '{}');
  });
  tearDown(() => db.close());

  Future<int> install(String id, [ReadyThemeChoice? choice]) async =>
      db.installReadyDesign(await _entry(id), loadAsset: _disk, choice: choice);

  test('install with a colour stores that theme, ready recoloured', () async {
    final id = await install(
      'ready_a4_sales_modern',
      const ReadyThemeChoice(accent: '#9F1239'),
    );
    final theme = (await _document(db, id)).theme!;
    expect(theme.accent, '#9F1239');
    expect(theme.onAccent, '#FFFFFF');
    final fills = [
      for (final b in (await _document(db, id)).resolveTheme().bands)
        for (final e in b.elements) e.boxStyle.fillHex,
    ];
    expect(fills, contains('#9F1239'));
  });

  test('install without a choice keeps the design default theme', () async {
    final id = await install('ready_a4_sales_modern');
    final theme = (await _document(db, id)).theme!;
    expect(theme.accent, '#155E75');
    expect(theme.accentSoft, '#ECFEFF');
  });

  test('thermal install with grayscale stores the grayscale flag', () async {
    final id = await install(
      'ready_80mm_sales_modern',
      const ReadyThemeChoice(grayscale: true),
    );
    final theme = (await _document(db, id)).theme!;
    expect(theme.grayscale, isTrue);
    expect(theme.accent, '#111827');
  });

  test('grayscale is ignored for sheet paper', () async {
    final id = await install(
      'ready_a4_sales_modern',
      const ReadyThemeChoice(grayscale: true),
    );
    expect((await _document(db, id)).theme!.grayscale, isFalse);
  });

  test('a design without roles ignores the colour', () async {
    final id = await install(
      'ready_a4_sales_classic',
      const ReadyThemeChoice(accent: '#9F1239'),
    );
    final doc = await _document(db, id);
    expect(doc.theme, isNull);
    expect(doc.isThemable, isFalse);
  });

  test('the editor save writes the theme and a reload reads it back', () async {
    final id = await install('ready_a4_sales_modern');
    final doc = await _document(db, id);
    final next = TemplateTheme.fromAccent('#1D4ED8');
    await saveTemplateLayout(
      db,
      templateId: id,
      document: doc.copyWith(theme: next),
    );
    expect((await _document(db, id)).theme, next);
    // Saving a document with no theme keeps the stored columns parseable.
    final stored = (await db.getTemplateWithData(id))!.tableSettings!;
    expect(stored.columnsJson, contains('"theme"'));
    expect(stored.columnsJson, contains('"columns"'));
  });

  test('export then import keeps the theme', () async {
    final id = await install(
      'ready_a4_sales_modern',
      const ReadyThemeChoice(accent: '#6D28D9'),
    );
    final copy = await db.importTemplateFromJson(
      await db.exportTemplateToJson(id),
    );
    final theme = (await _document(db, copy)).theme!;
    expect(theme.accent, '#6D28D9');
    expect(theme.accentSoft, (await _document(db, id)).theme!.accentSoft);
  });

  test('old rows (no theme key) build a document with no theme', () async {
    final id = await install('ready_a4_sales_classic');
    final stored = (await db.getTemplateWithData(id))!.tableSettings!;
    expect(stored.columnsJson, isNot(contains('theme')));
    expect((await _document(db, id)).theme, isNull);
  });
}
