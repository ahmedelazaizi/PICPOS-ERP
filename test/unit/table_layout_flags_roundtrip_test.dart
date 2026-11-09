// G4/G5 flags follow the Phase 2 style fields end to end:
// document → saveTemplateLayout → storage → buildDocument, and through
// export/import. Absent flags stay absent in storage.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/template_layout_writer.dart';
import 'package:picpos_erp/domain/printing/element_box_style.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

Future<TemplateDocument> _read(AppDatabase db, int id) async {
  final data = (await db.getTemplateWithData(id))!;
  return TemplateRenderPipeline.buildDocument(
    template: data.template,
    orderedElements: data.elements,
    tableSettings: data.tableSettings,
  );
}

Map<String, dynamic> _style(String? columnsJson) =>
    (jsonDecode(columnsJson!) as Map<String, dynamic>)['style']
        as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late int id;
  setUp(() async {
    db = AppDatabase.forTesting();
    id = await db.importTemplateFromJson(
      await File('assets/invoice_templates/thermal80_quick_sale.json')
          .readAsString(),
    );
  });
  tearDown(() => db.close());

  test('untouched table: neither key is written (storage byte-stable)', () async {
    final doc = await _read(db, id);
    expect(doc.table!.autoRowHeight, isFalse);
    expect(doc.table!.itemLayout, kItemLayoutTable);
    await saveTemplateLayout(db, templateId: id, document: doc);
    final style = _style((await db.getTableSettings(id))!.columnsJson);
    expect(style.containsKey('autoRowHeight'), isFalse);
    expect(style.containsKey('itemLayout'), isFalse);
  });

  test('autoRowHeight + stacked are saved and read back', () async {
    final doc = await _read(db, id);
    await saveTemplateLayout(
      db,
      templateId: id,
      document: TemplateDocument(
        paper: doc.paper,
        bands: doc.bands,
        table: doc.table!.copyWith(
          autoRowHeight: true,
          itemLayout: kItemLayoutStacked,
        ),
      ),
    );
    final style = _style((await db.getTableSettings(id))!.columnsJson);
    expect(style['autoRowHeight'], isTrue);
    expect(style['itemLayout'], 'stacked');

    final back = await _read(db, id);
    expect(back.table!.autoRowHeight, isTrue);
    expect(back.table!.itemLayout, kItemLayoutStacked);
    // pre-existing Phase 2 style survived the same write
    expect(back.table!.outerBorder, doc.table!.outerBorder);
    expect(back.table!.cellPaddingMm, doc.table!.cellPaddingMm);
  });

  test('turning the flags off removes the keys again', () async {
    final doc = await _read(db, id);
    TemplateDocument with_(TableSpec t) =>
        TemplateDocument(paper: doc.paper, bands: doc.bands, table: t);
    await saveTemplateLayout(
      db,
      templateId: id,
      document: with_(doc.table!.copyWith(autoRowHeight: true)),
    );
    await saveTemplateLayout(
      db,
      templateId: id,
      document: with_(doc.table!.copyWith(autoRowHeight: false)),
    );
    expect(
      _style((await db.getTableSettings(id))!.columnsJson).containsKey('autoRowHeight'),
      isFalse,
    );
  });

  test('unknown itemLayout text falls back to the default', () async {
    final doc = await _read(db, id);
    await saveTemplateLayout(
      db,
      templateId: id,
      document: TemplateDocument(
        paper: doc.paper,
        bands: doc.bands,
        table: doc.table!.copyWith(itemLayout: 'zigzag'),
      ),
    );
    // the writer persists what it is given; the reader normalises it
    final back = await _read(db, id);
    expect(back.table!.itemLayout, kItemLayoutTable);
  });

  test('export → import keeps table flags and element stack flags', () async {
    final doc = await _read(db, id);
    final totals = doc.bands.firstWhere((b) => b.id == BandId.totals);
    final flagged = totals.elements.first;
    await saveTemplateLayout(
      db,
      templateId: id,
      document: TemplateDocument(
        paper: doc.paper,
        bands: [
          for (final b in doc.bands)
            if (b.id == BandId.totals)
              b.copyWith(
                elements: [
                  for (final e in b.elements)
                    e.id == flagged.id
                        ? e.copyWith(
                            boxStyle: const ElementBoxStyle(
                              stack: 'totals',
                              hideWhenZero: true,
                            ),
                          )
                        : e,
                ],
              )
            else
              b,
        ],
        table: doc.table!.copyWith(
          autoRowHeight: true,
          itemLayout: kItemLayoutStacked,
        ),
      ),
    );

    final exported = await db.exportTemplateToJson(id);
    final copyId = await db.importTemplateFromJson(exported);
    final copy = await _read(db, copyId);

    expect(copy.table!.autoRowHeight, isTrue);
    expect(copy.table!.itemLayout, kItemLayoutStacked);
    final copyTotals = copy.bands.firstWhere((b) => b.id == BandId.totals);
    final flaggedCopy = copyTotals.elements.firstWhere(
      (e) => e.contentKey == flagged.contentKey,
    );
    expect(flaggedCopy.boxStyle.stack, 'totals');
    expect(flaggedCopy.boxStyle.hideWhenZero, isTrue);
    // elements that were not flagged stay plain
    expect(
      copyTotals.elements
          .where((e) => e.contentKey != flagged.contentKey)
          .every((e) => e.boxStyle.isPlain),
      isTrue,
    );
  });
}
