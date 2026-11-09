import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/ready_template_deployment.dart';
import 'package:picpos_erp/data/repositories/template_layout_writer.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/domain/printing/inline_print_tokens.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/paint_plan.dart';
import 'package:picpos_erp/services/printing/pdf_painter.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

import '../helpers/pdf_probe.dart';
import '../helpers/invoice_pdf_style_cases.dart';

const paper = PaperSpec(widthMm: 120, heightMm: 90, margins: MarginsMm.all(2));
TemplateElement element(
  String key, {
  ElementKind kind = ElementKind.text,
  String? label,
  ElementBoxStyle box = const ElementBoxStyle(),
}) => TemplateElement(
  id: key,
  contentKey: key,
  xMm: 0,
  yMm: 0,
  wMm: 100,
  hMm: 10,
  kind: kind,
  labelAr: label,
  boxStyle: box,
);
TemplateDocument document({
  List<TemplateElement> elements = const [],
  TableSpec? table,
}) => TemplateDocument(
  paper: paper,
  bands: [
    TemplateBand(
      id: BandId.info,
      heightMm: elements.isEmpty ? 0 : 10,
      elements: elements,
    ),
    TemplateBand(id: BandId.details, heightMm: 0, growsWithData: true),
  ],
  table: table,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  registerInvoicePdfStyleTests();

  for (final kind in [ElementKind.rect, ElementKind.text]) {
    test('$kind fill border and radius reach paint operations', () {
      const box = ElementBoxStyle(
        fillHex: '#112233',
        borderHex: '#445566',
        borderWidth: 2,
        radiusMm: 3,
      );
      final pages = LayoutEngine.paginate(
        document: document(
          elements: [element('value', kind: kind, box: box)],
        ),
        rows: [],
        values: {'value': 'hello'},
      );
      final op = planPage(pages.single).single;
      expect(op.boxStyle.fillHex, '#112233');
      expect(op.boxStyle.borderHex, '#445566');
      expect(op.boxStyle.borderWidth, 2);
      expect(op.boxStyle.radiusMm, 3);
    });
  }

  test(
    'zebra parity header text and standalone dashed header rule survive pagination',
    () {
      final pages = LayoutEngine.paginate(
        document: document(
          table: const TableSpec(
            columns: [
              TableColumn(key: 'name', labelAr: 'الصنف', labelEn: 'Item'),
            ],
            headerTextHex: '#FFFFFF',
            headerBackgroundHex: '#112233',
            alternateRowHex: '#EEEEEE',
            headerBottomRule: true,
            lineWidth: 2,
            lineDash: 'dashed',
            bilingualHeaders: true,
          ),
        ),
        rows: List.generate(20, (i) => ['row $i']),
      );
      expect(pages.length, greaterThan(1));
      for (final page in pages) {
        final ops = planPage(page);
        expect(
          ops.where((op) => op.kind == PaintKind.tableHeader).single.colorHex,
          '#FFFFFF',
        );
        final rule = ops.where((op) => op.kind == PaintKind.tableRule).single;
        expect(rule.lineDash, 'dashed');
        expect(rule.heightMm, closeTo(2 / 72 * 25.4, .0001));
        for (final row in page.tables.single.rows) {
          expect(
            ops
                .firstWhere((op) => op.id.contains('_r${row.sourceIndex}_'))
                .backgroundHex,
            row.sourceIndex.isOdd ? '#EEEEEE' : null,
          );
        }
      }
    },
  );

  test(
    'explicit padding reaches cells and increases short row height; absent styles stay unpadded',
    () {
      const plain = TableSpec(
        columns: [TableColumn(key: 'name', labelAr: 'Name')],
        rowHeightMm: 3,
      );
      final padded = LayoutEngine.paginate(
        document: document(table: plain.copyWith(cellPaddingMm: 2)),
        rows: [
          ['value'],
        ],
      );
      final original = LayoutEngine.paginate(
        document: document(table: plain),
        rows: [
          ['value'],
        ],
      );
      expect(padded.single.tables.single.rows.single.heightMm, greaterThan(7));
      expect(planPage(padded.single).first.paddingMm, 2);
      expect(planPage(original.single).first.paddingMm, 0);
      expect(original.single.tables.single.rows.single.heightMm, 3);
    },
  );

  test('inline Arabic tokens preserve unknown names and repeated values', () {
    expect(
      substitutePrintTokens(
        'شكراً {customer_name} — الكاشير {cashier_name} {unknown} {customer_name}',
        {'customer_name': 'سارة', 'cashier_name': 'أحمد'},
      ),
      'شكراً سارة — الكاشير أحمد {unknown} سارة',
    );
  });

  test(
    'page values and inline footer tokens resolve after pagination in PDF',
    () async {
      final doc =
          document(
            table: const TableSpec(
              columns: [TableColumn(key: 'name', labelAr: 'الصنف')],
            ),
          ).copyWith(
            bands: [
              const TemplateBand(
                id: BandId.details,
                heightMm: 0,
                growsWithData: true,
              ),
              TemplateBand(
                id: BandId.footer,
                heightMm: 10,
                repeatEachPage: true,
                elements: [
                  element('', label: 'صفحة {page_number} من {page_count}'),
                ],
              ),
            ],
          );
      final pages = LayoutEngine.paginate(
        document: doc,
        rows: List.generate(15, (i) => ['$i']),
      );
      expect(pages, hasLength(2));
      expect(planPage(pages.first).first.text, 'صفحة 1 من 2');
      expect(planPage(pages.last).first.text, 'صفحة 2 من 2');
      final probe = probePdf(await PdfPainter.paint(pages: pages));
      expect(probe.pages, hasLength(2));
      final firstPageText = probe.pages.first.texts
          .map((run) => run.text)
          .join();
      expect(firstPageText, contains('ﺻﻔﺤﺔ'));
      expect(firstPageText, contains('ﻣﻦ'));
      expect(firstPageText, contains('1'));
      expect(firstPageText, contains('2'));
      expect(
        probe.allTexts.map((text) => text.text).join(),
        isNot(contains('{page_number}')),
      );
      final fields = LayoutEngine.paginate(
        document: document(elements: [element('page_number')]),
        rows: [],
      );
      expect(planPage(fields.single).single.text, '1');
    },
  );

  test('bilingual header alone paints its background into PDF', () async {
    final doc = document(
      table: const TableSpec(
        columns: [TableColumn(key: 'name', labelAr: 'الصنف', labelEn: 'Item')],
        headerBackgroundHex: '#112233',
        bilingualHeaders: true,
      ),
    );
    final pages = LayoutEngine.paginate(
      document: doc,
      rows: [
        ['row'],
      ],
      values: {'v': 'value'},
    );
    final probe = probePdf(await PdfPainter.paint(pages: pages));
    expect(
      planPage(
        pages.single,
      ).firstWhere((op) => op.kind == PaintKind.tableHeader).backgroundHex,
      '#112233',
    );
    expect(probe.allTexts.map((t) => t.text), contains('Item'));
    expect(probe.pages.single.rects, isNotEmpty);
  });

  test(
    'saved box and table styles round-trip export/import and default extra styles keep fingerprints',
    () async {
      final db = AppDatabase.forTesting();
      try {
        final id = await db.importTemplateFromJson(
          jsonEncode({'name': 'roundtrip', 'elements': []}),
        );
        final doc = document(
          elements: [
            element(
              'text',
              box: const ElementBoxStyle(
                fillHex: '#112233',
                borderHex: '#445566',
                borderWidth: 2,
                radiusMm: 3,
              ),
            ),
          ],
          table: const TableSpec(
            columns: [TableColumn(key: 'name', labelAr: 'Item')],
            headerTextHex: '#FFFFFF',
            alternateRowHex: '#EEEEEE',
            headerBottomRule: true,
            lineDash: 'dotted',
          ),
        );
        await saveTemplateLayout(db, templateId: id, document: doc);
        final copy = await db.importTemplateFromJson(
          await db.exportTemplateToJson(id),
        );
        final stored = (await db.getTemplateWithData(copy))!;
        final restored = TemplateRenderPipeline.buildDocument(
          template: stored.template,
          orderedElements: stored.elements,
          tableSettings: stored.tableSettings,
        );
        final restoredBox = restored.bands.expand((b) => b.elements).single.boxStyle;
        expect(restoredBox.radiusMm, 3);
        expect(restoredBox.fillHex, '#112233');
        expect(restoredBox.borderHex, '#445566');
        expect(restoredBox.borderWidth, 2);
        expect(restored.table!.lineDash, 'dotted');
        expect(restored.table!.headerTextHex, '#FFFFFF');
        expect(restored.table!.alternateRowHex, '#EEEEEE');
        expect(restored.table!.headerBottomRule, isTrue);
        final plain = await db.importTemplateFromJson(
          jsonEncode({
            'name': 'plain',
            'elements': [
              {'type': 'text', 'content': 'hi'},
            ],
          }),
        );
        final original = (await db.getTemplateWithData(plain))!;
        final baseline = readyTemplateFingerprint(
          original.template,
          original.elements,
          original.tableSettings,
        );
        final defaultExtra = original.elements.single.copyWith(
          extraStyles: const Value('{"radiusMm":0}'),
        );
        expect(
          readyTemplateFingerprint(original.template, [
            defaultExtra,
          ], original.tableSettings),
          baseline,
        );
        final styled = original.elements.single.copyWith(
          extraStyles: const Value('{"radiusMm":2}'),
        );
        expect(
          readyTemplateFingerprint(original.template, [
            styled,
          ], original.tableSettings),
          isNot(baseline),
        );
      } finally {
        await db.close();
      }
    },
  );
}
