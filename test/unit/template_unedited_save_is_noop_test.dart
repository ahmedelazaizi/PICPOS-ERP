// An unedited editor save must change nothing — for every shipped design.
//
// The library card showed a column count that changed after the first editor
// save (A4 5 -> 6, 80mm 5 -> 4) with nothing changed on paper. Root cause: the
// card counted the eight legacy `show*` flags, which an install fills with
// defaults unrelated to `columns_json`, while the editor writer re-derives them
// from the columns on the first save. The printer only ever reads
// `columns_json`, so the card now counts the VISIBLE columns the printer prints.
//
// Real in-memory database. Every ready design is installed through the real
// gallery service, every legacy asset seed is imported, and the templates the
// database seeds itself are taken as they are; each is opened the way the
// editor opens it (`TemplateMigration.migrate` -> `buildDocument`), saved
// through the real writer, and compared before / after on: the library card
// column count, the full `columns_json` (columns, style, theme), the template
// row, the element rows and the paint ops of the real pipeline on a sample
// invoice.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_catalog.dart';
import 'package:picpos_erp/data/providers/providers.dart' show databaseProvider;
import 'package:picpos_erp/data/providers/ready_gallery_providers.dart';
import 'package:picpos_erp/data/providers/template_card_columns.dart';
import 'package:picpos_erp/data/providers/template_library_providers.dart';
import 'package:picpos_erp/data/repositories/template_layout_writer.dart';
import 'package:picpos_erp/domain/printing/element_box_style.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/template_mapper.dart' show elementKindFor;
import 'package:picpos_erp/domain/printing/template_theme.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/template_migration.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';
import 'package:picpos_erp/services/templated_invoice_service.dart';

Future<String> _disk(String f) =>
    File('assets/invoice_templates/$f').readAsString();

const _items = [
  {
    'name': 'قهوة عربية',
    'code': 'P-1',
    'unit': 'علبة',
    'quantity': 2.0,
    'price': 10.0,
    'discount': 1.0,
    'tax': 1.5,
    'total': 20.0,
    'note': 'ملاحظة',
    'barcode': '123456',
  },
  {
    'name': 'شاي أخضر',
    'code': 'P-2',
    'unit': 'كيس',
    'quantity': 1.0,
    'price': 5.0,
    'discount': 0.0,
    'tax': 0.75,
    'total': 5.0,
    'note': '',
    'barcode': '654321',
  },
];

/// Everything an unedited save must keep, in a comparable normal form.
class _Snap {
  _Snap({
    required this.columns,
    required this.style,
    required this.theme,
    required this.template,
    required this.elements,
    required this.positioned,
    required this.cardColumns,
    required this.tableColumns,
    required this.hasSettings,
    required this.ops,
    required this.geometry,
  });

  /// One string per column: key, labels, flex, decimals, align, visible, wrap.
  final List<String> columns;
  final Map<String, String> style;
  final String theme;
  final Map<String, Object?> template;
  final List<String> elements;
  final bool positioned;
  final int cardColumns;
  final int tableColumns;
  final bool hasSettings;
  final List<String> ops;

  /// The ops without any colour: what a colour-only edit must not move.
  final List<String> geometry;
}

String _op(PaintOp o, {required bool colours}) => [
  o.kind.name, o.leftMm, o.topMm, o.widthMm, o.heightMm, o.text, o.subText,
  o.fontSize, o.bold, o.align.name, o.paddingMm, o.strokeWidth, o.lineDash,
  o.band?.name, o.fitSingleLine,
  if (colours) ...[
    o.colorHex,
    o.backgroundHex,
    jsonEncode(o.boxStyle.toJson()),
  ],
].join('|');

/// An element row as the printer reads it. Free text moves from `content` to
/// the label on save and the fill / border from the legacy columns into
/// `extra_styles`; the printer reads the same words and box from either place.
String _element(InvoiceTemplateElement e) {
  final key = TemplateRenderPipeline.contentKeyOf(e);
  final c = e.content?.trim() ?? '';
  final freeText = const {'text', 'footer', 'note', 'label'}.contains(e.elementType);
  final words = freeText && c.isNotEmpty && c != e.elementType && c != 'footer_text'
      ? c
      : e.labelAr;
  final box = ElementBoxStyle.fromStorage(
    extraStyles: e.extraStyles,
    fillHex: e.backgroundColor,
    borderHex: e.borderColor,
    borderWidth: e.borderWidth,
  );
  return [
    elementKindFor(e.elementType, key).name,
    key,
    words,
    e.labelEn,
    e.fontSize,
    e.isBold,
    e.isVisible,
    switch (e.textAlign) {
      'start' => 'left',
      'end' => 'right',
      final a => a,
    },
    e.fontColor,
    jsonEncode(box.toJson()),
    // Not section: the legacy flow column a first save re-derives from the
    // band (ody -> info / party); only the version-1 reader looks at it.
    e.bandId,
    e.xMm,
    e.yMm,
    e.wMm,
    e.hMm,
    e.condition,
  ].join('|');
}

Future<_Snap> _snap(AppDatabase db, int id) async {
  final data = (await db.getTemplateWithData(id))!;
  final t = data.template;
  final document = TemplateRenderPipeline.buildDocument(
    template: t,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(
      data.elements,
    ),
    tableSettings: data.tableSettings,
  );
  final pages = LayoutEngine.paginate(
    document: document,
    rows: TemplateRenderPipeline.buildRows(_items, document.table, 2),
    values: {'company_name': 'شركة الاختبار', 'total': '25.00'},
  );
  final plans = [for (final p in pages) ...planPage(p)];

  // The EFFECTIVE table — what the printer builds from the stored JSON or, for
  // a legacy seed without one, from the legacy flags. (A first save writes the
  // flag-derived columns out as JSON; that is a change of form, not of print.)
  final table = document.table;
  return _Snap(
    columns: [
      for (final c in table?.columns ?? const <TableColumn>[])
        [
          c.key, c.labelAr, c.labelEn, c.flex, c.decimals, c.align.name,
          c.visible, c.wrap, c.formula, //
        ].join('|'),
    ],
    style: table == null
        ? const {}
        : {
            'kind': table.kind.name,
            'fontSize': '${table.fontSize}',
            'headerFontSize': '${table.headerFontSize}',
            'rowHeightMm': '${table.rowHeightMm}',
            'headerRowHeightMm': '${table.headerRowHeightMm}',
            'bilingualHeaders': '${table.bilingualHeaders}',
            'centerHeaders': '${table.centerHeaders}',
            'repeatHeader': '${table.repeatHeader}',
            'keepRowTogether': '${table.keepRowTogether}',
            'outerBorder': '${table.outerBorder}',
            'horizontalLines': '${table.horizontalLines}',
            'verticalLines': '${table.verticalLines}',
            'lineWidth': '${table.lineWidth}',
            'lineColorHex': '${table.lineColorHex}',
            'headerBackgroundHex': '${table.headerBackgroundHex}',
            'cellPaddingMm': '${table.cellPaddingMm}',
            'headerTextHex': '${table.headerTextHex}',
            'alternateRowHex': '${table.alternateRowHex}',
            'headerBottomRule': '${table.headerBottomRule}',
            'lineDash': table.lineDash,
            'autoRowHeight': '${table.autoRowHeight}',
            'itemLayout': table.itemLayout,
          },
    theme: jsonEncode(document.theme?.toJson()),
    template: {
      'paperWidth': t.paperWidth,
      'paperHeight': t.paperHeight,
      'margins': t.margins,
      'layoutVersion': t.layoutVersion,
      // The bands as the editor / printer build them, not the stored JSON:
      // a first save writes the derived heights out (a change of form only).
      'bands': [
        for (final b in document.bands)
          '${b.id.name}:${b.heightMm}:${b.autoHeight}',
      ].join(','),
    },
    // Row order is the z-order inside a band; the paint ops (compared below)
    // already prove it, so rows are compared as a set.
    elements: [for (final e in data.elements) _element(e)]..sort(),
    positioned: data.elements.every((e) => e.bandId != null && e.xMm != null),
    cardColumns: visibleColumnCountOf(data.tableSettings),
    tableColumns: document.table?.visibleColumns.length ?? 0,
    hasSettings: data.tableSettings != null,
    ops: [for (final o in plans) _op(o, colours: true)],
    geometry: [for (final o in plans) _op(o, colours: false)],
  );
}

/// Exactly what `editorInitialStateProvider` does when the editor opens.
Future<TemplateDocument> _open(AppDatabase db, int id) async {
  await TemplateMigration.migrate(db, id);
  final data = (await db.getTemplateWithData(id))!;
  return TemplateRenderPipeline.buildDocument(
    template: data.template,
    orderedElements: TemplatedInvoiceService.orderElementsForPrint(
      data.elements,
    ),
    tableSettings: data.tableSettings,
  );
}

/// The first line that differs — a failure names the row, not a 60-line dump.
String _diff(List<String> a, List<String> b) {
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : '<none>';
    final y = i < b.length ? b[i] : '<none>';
    if (x != y) return '#$i $x  ->  $y';
  }
  return 'equal';
}

/// Asserts that an unedited save left [label] exactly as it was.
Future<void> _expectUneditedSaveIsNoop(
  AppDatabase db,
  int id,
  String label,
) async {
  final document = await _open(db, id);
  final before = await _snap(db, id);
  await saveTemplateLayout(db, templateId: id, document: document);
  final after = await _snap(db, id);

  expect(after.columns, before.columns, reason: '$label: columns');
  expect(after.style, before.style, reason: '$label: table style');
  expect(after.theme, before.theme, reason: '$label: theme');
  expect(after.template, before.template, reason: '$label: template row');
  // A flow-layout legacy seed has no coordinates yet: the first save writes the
  // ones the editor derived (a change of form). Its paint ops, below, prove
  // that the derivation is the layout the printer already used.
  if (before.positioned) {
    expect(after.elements, before.elements, reason: '$label: element rows ${_diff(before.elements, after.elements)}');
  }
  expect(after.ops, before.ops, reason: '$label: printed paint ops ${_diff(before.ops, after.ops)}');
  expect(
    after.cardColumns,
    before.cardColumns,
    reason: '$label: library card column count',
  );
  // The card counts what the printer prints; a template with no table row has
  // no table (the in-memory default of uildTable is not one) — and an
  // unedited save must not invent one.
  expect(
    before.cardColumns,
    before.hasSettings ? before.tableColumns : 0,
    reason: '$label: card',
  );
  expect(after.hasSettings, before.hasSettings, reason: '$label: table row');
}

InvoiceTableSetting _settings({
  String? columnsJson,
  bool showDiscount = false,
}) => InvoiceTableSetting(
  id: 1,
  templateId: 1,
  xPosition: 0,
  yPosition: 200,
  width: 500,
  fontSize: 9,
  showIndex: true,
  showProductCode: false,
  showProductName: true,
  showQuantity: true,
  showUnitPrice: true,
  showDiscount: showDiscount,
  showTax: false,
  showTotal: true,
  showUnit: false,
  showBarcode: false,
  showNotes: false,
  headerBgColor: '#333333',
  headerTextColor: '#FFFFFF',
  headerFontSize: 9,
  rowBgColor: '#FFFFFF',
  rowHeight: 6,
  tableKind: 'items',
  columnsJson: columnsJson,
);

String _json(List<Map<String, Object?>> columns, {Object? theme}) =>
    jsonEncode({
      'schemaVersion': 1,
      'columns': columns,
      'style': {'fontSize': 9.0},
      'theme': ?theme,
    });

Map<String, Object?> _col(String key, {bool visible = true}) => {
  'key': key,
  'labelAr': key,
  'flex': 1.0,
  'visible': visible,
};

List<ReadyCatalogEntry> _catalog() => parseReadyCatalog(
  File('assets/invoice_templates/$kReadyCatalogFile').readAsStringSync(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;

  setUpAll(() => db = AppDatabase.forTesting());
  tearDownAll(() => db.close());

  group('library card column count = visible columns the printer prints', () {
    test('a hidden column and the theme / style entries are not counted', () {
      final s = _settings(
        columnsJson: _json([
          _col('name'),
          _col('quantity'),
          _col('price'),
          _col('discount', visible: false),
          _col('tax', visible: false),
        ], theme: {'accent': '#155E75', 'accentSoft': '#ECFEFF'}),
      );
      expect(visibleColumnCountOf(s), 3);
    });

    test('columns_json wins over contradicting legacy show flags', () {
      // The flags say five columns; the printer reads the two in the JSON.
      final s = _settings(columnsJson: _json([_col('name'), _col('total')]));
      expect(visibleColumnCountOf(s), 2);
    });

    test('without columns_json the legacy flags still decide', () {
      expect(visibleColumnCountOf(_settings()), 5); // index name qty price total
      expect(visibleColumnCountOf(_settings(showDiscount: true)), 6);
    });

    test('no table settings counts nothing', () {
      expect(visibleColumnCountOf(null), 0);
    });
  });

  group('unedited editor save is a no-op', () {
    for (final e in _catalog()) {
      test('ready design ${e.id}', () async {
        final id = await DbReadyGalleryService(
          db,
          loadAsset: _disk,
        ).install(e.id);
        await _expectUneditedSaveIsNoop(db, id, e.id);
      }, timeout: const Timeout(Duration(minutes: 2)));
    }

    final legacyFiles = [
      for (final f in Directory('assets/invoice_templates').listSync())
        if (f is File && f.path.endsWith('.json')) f,
    ];
    for (final f in legacyFiles) {
      final name = f.uri.pathSegments.last;
      test('legacy asset seed $name', () async {
        final id = await db.importTemplateFromJson(await f.readAsString());
        await _expectUneditedSaveIsNoop(db, id, name);
      }, timeout: const Timeout(Duration(minutes: 2)));
    }

    test('legacy templates seeded by the database itself', () async {
      final ids = [
        for (final t in await db.getAllTemplates())
          if (t.templateCategory != 'barcode') t.id,
      ];
      expect(ids, isNotEmpty);
      var withTable = 0;
      for (final id in ids) {
        final data = (await db.getTemplateWithData(id))!;
        if (data.tableSettings != null) withTable++;
        await _expectUneditedSaveIsNoop(
          db,
          id,
          'seed #$id ${data.template.name}',
        );
      }
      expect(withTable, greaterThan(0));
    }, timeout: const Timeout(Duration(minutes: 5)));
  });

  group('the library card keeps its count across the first save', () {
    test('A4 modern and 80mm modern', () async {
      final service = DbReadyGalleryService(db, loadAsset: _disk);
      final a4 = await service.install('ready_a4_sales_modern');
      final mm80 = await service.install('ready_80mm_sales_modern');
      final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);

      Future<Map<int, int>> counts() async => {
        for (final c in await container.read(templateCardsProvider.future))
          c.id: c.columnCount,
      };

      final before = await counts();
      for (final id in [a4, mm80]) {
        await saveTemplateLayout(
          db,
          templateId: id,
          document: await _open(db, id),
        );
      }
      container.invalidate(templateCardsProvider);
      final after = await counts();

      expect(after[a4], before[a4]);
      expect(after[mm80], before[mm80]);
      for (final id in [a4, mm80]) {
        final doc = await _open(db, id);
        expect(after[id], doc.table!.visibleColumns.length);
      }
    });
  });

  group('a colour-only edit changes only the theme', () {
    const next = '#B91C1C';
    var themed = 0;

    for (final e in _catalog()) {
      test('ready design ${e.id}', () async {
        final id = await DbReadyGalleryService(
          db,
          loadAsset: _disk,
        ).install(e.id);
        final document = await _open(db, id);
        if (document.theme == null) return; // not a themable design
        themed++;
        final before = await _snap(db, id);

        // Exactly what the editor's colour dialog applies (`setTheme`).
        await saveTemplateLayout(
          db,
          templateId: id,
          document: document.copyWith(theme: TemplateTheme.fromAccent(next)),
        );
        final after = await _snap(db, id);

        expect(after.theme, isNot(before.theme), reason: '${e.id}: theme');
        expect(
          jsonDecode(after.theme),
          containsPair('accent', next),
          reason: '${e.id}: new accent stored',
        );
        expect(after.columns, before.columns, reason: '${e.id}: columns');
        expect(after.style, before.style, reason: '${e.id}: style');
        expect(after.template, before.template, reason: '${e.id}: template');
        expect(after.elements, before.elements, reason: '${e.id}: elements');
        expect(after.cardColumns, before.cardColumns);
        expect(
          after.geometry,
          before.geometry,
          reason: '${e.id}: only colours may move on paper',
        );
      }, timeout: const Timeout(Duration(minutes: 2)));
    }

    test('some designs are themable (the loop above is not vacuous)', () {
      expect(themed, greaterThan(0));
    });
  });

  test('writer keeps a stored thermal paper height untouched', () async {
    final id = await DbReadyGalleryService(
      db,
      loadAsset: _disk,
    ).install('ready_80mm_sales_classic');
    await db.updateTemplate(
      id,
      const InvoiceTemplatesCompanion(paperHeight: Value(200)),
    );
    final before = (await db.getTemplateById(id))!;
    await saveTemplateLayout(db, templateId: id, document: await _open(db, id));
    final after = (await db.getTemplateById(id))!;
    expect(before.paperHeight, 200);
    expect(after.paperWidth, before.paperWidth);
    expect(after.paperHeight, before.paperHeight);
  });
}
