import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/template_layout_writer.dart';
import 'package:picpos_erp/domain/printing/print_values.dart';
import 'package:picpos_erp/domain/printing/tax_breakdown.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

import '../../tool/ready_templates/generate.dart';
import '../helpers/long_invoice_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUpAll(() => db = AppDatabase.forTesting());
  tearDownAll(() => db.close());

  for (final path in generatedTemplates().keys) {
    test(
      '$path: short tables are followed immediately by finance cards',
      () async {
        final id = await db.importTemplateFromJson(
          await File(path).readAsString(),
        );
        final stored = (await db.getTemplateWithData(id))!;
        final document = TemplateRenderPipeline.buildDocument(
          template: stored.template,
          orderedElements: stored.elements,
          tableSettings: stored.tableSettings,
        );
        expect(document.bandById(BandId.details)!.autoHeight, isTrue);
        expect(document.table!.centerHeaders, isTrue);
        for (final count in [1, 5]) {
          final pages = LayoutEngine.paginate(
            document: document,
            rows: TemplateRenderPipeline.buildRows(
              stressItems(count, longNames: false),
              document.table,
              3,
            ),
            values: TemplateRenderPipeline.buildValues(
              document,
              samplePayload(),
            ),
          );
          expect(pages, hasLength(1));
          final page = pages.single;
          if (document.table!.itemLayout != kItemLayoutStacked) {
            expect(
              page.tables.single.headerCells.every(
                (c) => c.align == ColumnAlign.center,
              ),
              isTrue,
            );
            expect(
              page.tables.single.rows.first.cells.map((c) => c.align),
              document.table!.visibleColumns.map((c) => c.align),
            );
          }
          final tableEnd =
              page.tables.last.yMm + page.tables.last.totalHeightMm;
          final financeTop = page.elements
              .where((e) => e.band == BandId.totals)
              .map((e) => e.yMm)
              .reduce((a, b) => a < b ? a : b);
          expect(
            financeTop - tableEnd,
            inInclusiveRange(0, 6),
            reason: '$count rows leave a gap',
          );
          final textBoxes = page.elements
              .where((e) => e.kind == ElementKind.text)
              .toList();
          for (var i = 0; i < textBoxes.length; i++) {
            for (var j = i + 1; j < textBoxes.length; j++) {
              expect(
                intersect(textBoxes[i], textBoxes[j]),
                isFalse,
                reason: '${textBoxes[i].id} overlaps ${textBoxes[j].id}',
              );
            }
          }
        }
        if (path.endsWith('ready_a4_sales_modern.json')) {
          final legacy = document.copyWith(
            bands: [
              for (final band in document.bands)
                band.id == BandId.details
                    ? band.copyWith(autoHeight: false)
                    : band,
            ],
          );
          final page = LayoutEngine.paginate(
            document: legacy,
            rows: TemplateRenderPipeline.buildRows(
              stressItems(1, longNames: false),
              legacy.table,
              3,
            ),
            values: TemplateRenderPipeline.buildValues(legacy, samplePayload()),
          ).single;
          final tableEnd =
              page.tables.single.yMm + page.tables.single.totalHeightMm;
          final financeTop = page.elements
              .where((e) => e.band == BandId.totals)
              .map((e) => e.yMm)
              .reduce((a, b) => a < b ? a : b);
          expect(
            financeTop - tableEnd,
            greaterThan(6),
            reason: 'legacy reserved-height behavior must remain opt-in',
          );
          await saveTemplateLayout(db, templateId: id, document: document);
          final saved = (await db.getTemplateWithData(id))!;
          final restored = TemplateRenderPipeline.buildDocument(
            template: saved.template,
            orderedElements: saved.elements,
            tableSettings: saved.tableSettings,
          );
          expect(restored.table!.centerHeaders, isTrue);
          expect(restored.bandById(BandId.details)!.autoHeight, isTrue);
          final encoded = jsonDecode(saved.tableSettings!.columnsJson!) as Map;
          expect((encoded['style'] as Map)['centerHeaders'], isTrue);
        }
      },
    );
  }
}

bool intersect(PositionedElement a, PositionedElement b) =>
    a.xMm < b.xMm + b.wMm - 0.01 &&
    b.xMm < a.xMm + a.wMm - 0.01 &&
    a.yMm < b.yMm + b.hMm - 0.01 &&
    b.yMm < a.yMm + a.hMm - 0.01;

PrintPayload samplePayload() => PrintPayload(
  invoiceNumber: 'INV-1',
  date: DateTime(2026, 11, 8, 14, 30),
  companyName: 'متجر الأمل',
  companyNameEn: 'AL AMAL',
  companyAddress: 'عمّان',
  companyPhone: '065123456',
  companyTaxId: '123456',
  customerName: kLongCustomer,
  customerAddress: 'عمّان',
  customerPhone: '0791234567',
  customerTaxNumber: '987654',
  cashierName: 'أحمد',
  saleType: 'default',
  subtotal: 100,
  discount: 5,
  tax: 15.2,
  deliveryFee: 0,
  total: 110.2,
  paid: 100,
  remaining: 10.2,
  cashAmount: 60,
  bankAmount: 40,
  decimals: 3,
  taxBreakdown: const [
    TaxBreakdownLine(ratePercent: 16, taxable: 95, tax: 15.2),
  ],
);
