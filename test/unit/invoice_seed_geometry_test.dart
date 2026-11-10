import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/editor_sample_values.dart';
import 'package:picpos_erp/domain/printing/print_test_scenarios.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

import '../helpers/band_overlap.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'every ready seed fits its paper and keeps distinct element boxes separate',
    () async {
      final db = AppDatabase.forTesting();
      try {
        final files = Directory('assets/invoice_templates')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.json'))
            .toList();
        expect(files, hasLength(25));
        for (final file in files) {
          final id = await db.importTemplateFromJson(await file.readAsString());
          final stored = (await db.getTemplateWithData(id))!;
          final doc = TemplateRenderPipeline.buildDocument(
            template: stored.template,
            orderedElements: stored.elements,
            tableSettings: stored.tableSettings,
          );
          final rows = List.generate(
            20,
            (_) => List.filled(doc.table?.visibleColumns.length ?? 0, '123.00'),
          );
          final values = {
            for (final band in doc.bands)
              for (final el in band.elements)
                if (el.contentKey.isNotEmpty) el.contentKey: '123',
          };
          final pages = LayoutEngine.paginate(
            document: doc,
            rows: rows,
            values: values,
          );
          expect(pages, isNotEmpty, reason: file.path);
          final placedIds = pages.expand((page) => page.elements).map((element) => element.id).toSet();
          for (final band in doc.bands.where((band) => !band.growsWithData)) {
            for (final el in band.elements.where((el) => el.visible && (el.condition == null || el.condition!.isEmpty))) {
              expect(placedIds, contains(el.id), reason: '${file.path}: ${el.id} disappeared');
            }
          }
          if (doc.table != null) {
            expect(pages.expand((page) => page.tables).expand((table) => table.rows).length, 20, reason: file.path);
          }
          for (final page in pages) {
            for (final el in page.elements) {
              expect(
                el.xMm,
                greaterThanOrEqualTo(0),
                reason: '${file.path}: ${el.id}',
              );
              expect(
                el.xMm + el.wMm,
                lessThanOrEqualTo(page.widthMm + .01),
                reason: '${file.path}: ${el.id}',
              );
              expect(el.yMm, greaterThanOrEqualTo(0), reason: file.path);
              expect(
                el.yMm + el.hMm,
                lessThanOrEqualTo(page.heightMm + .01),
                reason: '${file.path}: ${el.id}',
              );
            }
            for (var i = 0; i < page.elements.length; i++) {
              for (final second in page.elements.skip(i + 1)) {
                final first = page.elements[i];
                final overlap =
                    first.xMm < second.xMm + second.wMm - .01 &&
                    second.xMm < first.xMm + first.wMm - .01 &&
                    first.yMm < second.yMm + second.hMm - .01 &&
                    second.yMm < first.yMm + first.hMm - .01;
                expect(
                  overlap,
                  isFalse,
                  reason: '${file.path}: ${first.id} overlaps ${second.id}',
                );
              }
            }
            for (final table in page.tables) {
              for (final el in page.elements) {
                final overlapsTable = el.xMm < table.xMm + table.wMm - .01 &&
                    table.xMm < el.xMm + el.wMm - .01 &&
                    el.yMm < table.yMm + table.totalHeightMm - .01 &&
                    table.yMm < el.yMm + el.hMm - .01;
                expect(overlapsTable, isFalse, reason: '${file.path}: ${el.id} overlaps item table');
              }
              expect(
                table.xMm + table.wMm,
                lessThanOrEqualTo(page.widthMm + .01),
                reason: file.path,
              );
              expect(
                table.yMm + table.totalHeightMm,
                lessThanOrEqualTo(page.heightMm + .01),
                reason: file.path,
              );
            }
          }
        }
      } finally {
        await db.close();
      }
    },
  );

  group('default Dart seeds (seedDefaultTemplates)', () {
    Future<TemplateDocument> load(AppDatabase db, int id) async {
      final stored = (await db.getTemplateWithData(id))!;
      return TemplateRenderPipeline.buildDocument(
        template: stored.template,
        orderedElements: stored.elements,
        tableSettings: stored.tableSettings,
      );
    }

    Map<String, String> sampleValues(TemplateDocument doc) {
      final payload = buildPrintScenarios().first.payload;
      return withSamplePaymentSplit(
        TemplateRenderPipeline.buildValues(doc, payload),
        payload,
      );
    }

    test('no two printed boxes overlap in a band (header title vs company '
        'block included)', () async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        final templates = await db.getAllTemplates();
        final a4 = templates.where((t) => t.name == 'فاتورة A4').toList();
        expect(a4, hasLength(1));
        expect(templates.length, greaterThanOrEqualTo(7));
        for (final t in templates) {
          final doc = await load(db, t.id);
          final values = sampleValues(doc);
          // the worst case: every field filled, every `x > 0` row shown
          final full = {
            ...values,
            for (final band in doc.bands)
              for (final el in band.elements)
                if (el.contentKey.isNotEmpty) el.contentKey: '123',
          };
          expect(bandOverlaps(doc, values), isEmpty, reason: t.name);
          expect(bandOverlaps(doc, full), isEmpty, reason: t.name);
        }
      } finally {
        await db.close();
      }
    });

    test('the check does catch the old title box (x 61, w 78)', () async {
      final db = AppDatabase.forTesting();
      try {
        await db.seedDefaultTemplates();
        final t = (await db.getAllTemplates()).firstWhere(
          (t) => t.name == 'فاتورة A4',
        );
        final title = (await db.getTemplateElements(t.id)).firstWhere(
          (e) => e.content == 'فاتورة ضريبية · TAX INVOICE',
        );
        // fixed seed: title clear of the company block (ends x 97) and logo (167)
        expect(title.xMm, greaterThanOrEqualTo(97));
        expect(title.xMm! + title.wMm!, lessThanOrEqualTo(167));

        await (db.update(db.invoiceTemplateElements)
              ..where((e) => e.id.equals(title.id)))
            .write(
              const InvoiceTemplateElementsCompanion(
                xMm: Value(61.0),
                wMm: Value(78.0),
              ),
            );
        final doc = await load(db, t.id);
        final problems = bandOverlaps(doc, sampleValues(doc));
        expect(problems, isNotEmpty);
        // (company_name_en is empty in the sample, so it does not print)
        expect(problems.join('\n'), contains('company_address'));
      } finally {
        await db.close();
      }
    });
  });
}
