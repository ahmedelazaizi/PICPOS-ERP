// Layout engine contract for long invoices, for every ready template seed:
// no row cap, header repeated per page, totals/footer exactly where the design
// says (after the last row), nothing overlapping or leaving the page.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/printing/template_document.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

import '../helpers/long_invoice_harness.dart';

const _eps = .01;

bool _overlap(
  double ax, double ay, double aw, double ah,
  double bx, double by, double bw, double bh,
) =>
    ax < bx + bw - _eps && bx < ax + aw - _eps &&
    ay < by + bh - _eps && by < ay + ah - _eps;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUpAll(() => db = AppDatabase.forTesting());
  tearDownAll(() => db.close());

  final seeds = Directory(kSeedDir)
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .map((f) => f.uri.pathSegments.last)
      .toList()
    ..sort();

  Future<TemplateDocument> load(String seed, Map<String, dynamic> style) async {
    final json = jsonDecode(await File('$kSeedDir/$seed').readAsString())
        as Map<String, dynamic>;
    final settings = json['tableSettings'];
    if (style.isNotEmpty && settings is Map<String, dynamic>) {
      settings['style'] = {
        ...(settings['style'] as Map<String, dynamic>? ?? const {}),
        ...style,
      };
    }
    final id = await db.importTemplateFromJson(jsonEncode(json));
    final stored = (await db.getTemplateWithData(id))!;
    return TemplateRenderPipeline.buildDocument(
      template: stored.template,
      orderedElements: stored.elements,
      tableSettings: stored.tableSettings,
    );
  }

  final variants = <String, Map<String, dynamic>>{
    'default': const {},
    'autoRowHeight': const {'autoRowHeight': true},
    'stacked': const {'autoRowHeight': true, 'itemLayout': 'stacked'},
  };

  for (final seed in seeds) {
    for (final v in variants.entries) {
      for (final n in const [1, 5, 40, 120, 600]) {
        test('$seed [${v.key}] $n rows', () async {
          final doc = await load(seed, v.value);
          final table = doc.table;
          if (table == null) return; // no items table: nothing to flow
          final rows = TemplateRenderPipeline.buildRows(
            stressItems(n),
            table,
            2,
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

          // ── rows: every one, once, in order ──────────────────────────────
          final placed = [
            for (final p in pages)
              for (final t in p.tables)
                for (final r in t.rows) r.sourceIndex,
          ];
          expect(placed, List.generate(n, (i) => i), reason: 'row cap/loss');

          for (final (pi, page) in pages.indexed) {
            // paper model
            if (doc.paper.isContinuous) {
              expect(page.heightMm, lessThanOrEqualTo(kMaxContinuousPageMm));
            } else {
              expect(page.heightMm, doc.paper.heightMm);
            }

            // header repeated on every slice that holds rows
            for (final t in page.tables) {
              if (table.repeatHeader || identical(t, pages.first.tables.first)) {
                expect(t.headerHeightMm, greaterThan(0), reason: 'no header p$pi');
              }
              var cursor = t.yMm + t.headerHeightMm;
              for (final r in t.rows) {
                expect(r.yMm, greaterThanOrEqualTo(cursor - _eps), reason: 'rows overlap');
                expect(r.heightMm, greaterThan(0));
                cursor = r.yMm + r.heightMm;
              }
              expect(t.yMm + t.totalHeightMm, lessThanOrEqualTo(page.heightMm + _eps));
              expect(t.xMm + t.wMm, lessThanOrEqualTo(page.widthMm + _eps));
            }

            // elements: in bounds, not on each other, not on the table
            for (final (i, a) in page.elements.indexed) {
              expect(a.xMm, greaterThanOrEqualTo(-_eps), reason: a.id);
              expect(a.xMm + a.wMm, lessThanOrEqualTo(page.widthMm + _eps), reason: a.id);
              expect(a.yMm, greaterThanOrEqualTo(-_eps), reason: a.id);
              expect(a.yMm + a.hMm, lessThanOrEqualTo(page.heightMm + _eps), reason: a.id);
              for (final b in page.elements.skip(i + 1)) {
                expect(
                  _overlap(a.xMm, a.yMm, a.wMm, a.hMm, b.xMm, b.yMm, b.wMm, b.hMm),
                  isFalse,
                  reason: '${a.id} overlaps ${b.id} (page ${pi + 1})',
                );
              }
              for (final t in page.tables) {
                expect(
                  _overlap(a.xMm, a.yMm, a.wMm, a.hMm, t.xMm, t.yMm, t.wMm, t.totalHeightMm),
                  isFalse,
                  reason: '${a.id} overlaps the items table (page ${pi + 1})',
                );
              }
            }
          }

          // ── totals / footer: after the last row ──────────────────────────
          final last = pages.last;
          final lastTableBottom = last.tables.isEmpty
              ? 0.0
              : last.tables.map((t) => t.yMm + t.totalHeightMm).reduce((a, b) => a > b ? a : b);
          for (final band in doc.bands.where((b) => b.id == BandId.totals)) {
            final ids = {for (final e in band.elements) e.id};
            for (final (pi, page) in pages.indexed) {
              final here = page.elements.where((e) => ids.contains(e.id));
              if (pi < pages.length - 1) {
                expect(here, isEmpty, reason: 'totals printed before the last page');
              }
            }
            for (final e in last.elements.where((e) => ids.contains(e.id))) {
              expect(e.yMm, greaterThanOrEqualTo(lastTableBottom - _eps),
                  reason: 'totals element ${e.id} above the last row');
            }
          }
          for (final band in doc.bands.where((b) => b.id == BandId.footer)) {
            final pinned = band.repeatEachPage && !doc.paper.isContinuous;
            final ids = {for (final e in band.elements) e.id};
            for (final id in ids) {
              final count = pages.where((p) => p.elements.any((e) => e.id == id)).length;
              expect(count, pinned ? pages.length : 1,
                  reason: 'footer element $id printed on $count of ${pages.length} pages');
            }
            if (!pinned) {
              for (final e in last.elements.where((e) => ids.contains(e.id))) {
                expect(e.yMm, greaterThanOrEqualTo(lastTableBottom - _eps),
                    reason: 'footer ${e.id} above the last row');
              }
            }
          }
        }, timeout: const Timeout(Duration(minutes: 3)));
      }
    }
  }
}
