import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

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
}
