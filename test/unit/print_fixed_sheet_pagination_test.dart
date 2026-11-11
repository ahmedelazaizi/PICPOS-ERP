// A continuous-roll (thermal) invoice sent to a FIXED sheet (A4 / PDF printer)
// must paginate at row boundaries instead of being clipped to the first sheet.
//
// Field report: SINV-5 (35 rows, 80 mm design) on "Microsoft Print To PDF"
// printed one A4 page with ~14 rows and no totals. The `printing` Windows
// plugin draws every PDF page 1:1 on the driver sheet, so a 700 mm page is cut.
//
// Drives the real pipeline (printWithTemplate → TemplateRenderPipeline →
// LayoutEngine → PdfPainter) and reads the produced PDF back with the probe;
// the sheet clipping is emulated by comparing each PDF page with the sheet.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart';
import 'package:picpos_erp/services/printing/print_target.dart';
import 'package:picpos_erp/services/printing/template_render_pipeline.dart';

import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';

const _mmToPt = 72 / 25.4;
const _sheetMm = 297.0;

/// Fixed sheet whose printer is NOT confirmed (dialog-like): the roll is
/// paginated as is, never swapped for another template.
const _paginateOnly = PrintTarget.sheet(_sheetMm, 'test', known: false);
const _roll = PrintTarget.roll('test');

const _seeds = {
  '80mm': 'ready/80mm/ready_80mm_sales_classic.json',
  '58mm': 'ready/58mm/ready_58mm_sales_classic.json',
  'thermal80 (legacy seed)': 'thermal_classic.json',
};
const _a4Seed = 'ready/a4/ready_a4_sales_classic.json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUpAll(() => db = AppDatabase.forTesting());
  tearDownAll(() => db.close());

  Future<PdfProbe> render(String seed, int n, PrintTarget target) async =>
      probePdf(
        await renderSeedInvoice(
          db,
          seed,
          stressItems(n, longNames: false),
          printTarget: target,
        ),
      );

  /// What a fixed-sheet driver would print: every page that is taller than
  /// the sheet loses everything below the sheet edge.
  double clippedPts(PdfProbe p) => p.pages.fold(
    0.0,
    (s, pg) =>
        s + (pg.heightPts - _sheetMm * _mmToPt).clamp(0, double.infinity),
  );

  void expectComplete(PdfProbe probe, int n, {required bool sheet}) {
    final runs = priceRuns(probe, n);
    final byRow = <int, int>{};
    for (final r in runs) {
      byRow[r.index] = (byRow[r.index] ?? 0) + 1;
    }
    expect(byRow.keys.toSet(), {
      for (var i = 0; i < n; i++) i,
    }, reason: 'rows lost');
    expect(byRow.values.every((c) => c == 1), isTrue, reason: 'row duplicated');

    final ordered = [...runs]
      ..sort((a, b) {
        final byPage = a.page.compareTo(b.page);
        return byPage != 0 ? byPage : b.y.compareTo(a.y);
      });
    expect([for (final r in ordered) r.index], List.generate(n, (i) => i));

    // a row is never cut across sheets: price and name sit on the same page
    final markerPage = <String, int>{};
    for (final t in probe.allTexts) {
      markerPage.putIfAbsent(t.text, () => t.page);
    }
    for (final r in runs) {
      expect(
        markerPage[rowMarker(r.index)],
        r.page,
        reason: 'row ${r.index} split',
      );
    }

    // totals: printed once, on the LAST sheet only
    final last = probe.pages.last.index;
    final subtotal = itemsSubtotal(stressItems(n, longNames: false));
    final grand = subtotal - 5 + 20;
    for (final v in [subtotal, grand]) {
      final at = numberRuns(probe, v);
      expect(at, isNotEmpty, reason: 'total $v not printed');
      expect(at.every((t) => t.page == at.first.page), isTrue);
      expect(
        at.first.page,
        probe.pages.last.index,
        reason: 'total not on last sheet ($last)',
      );
    }
    if (sheet) {
      expect(probe.pageCount, greaterThan(1));
      expect(
        clippedPts(probe),
        lessThanOrEqualTo(1),
        reason: 'content exceeds the sheet',
      );
      for (final p in probe.pages) {
        for (final t in p.texts) {
          expect(t.y, inInclusiveRange(0, p.heightPts), reason: t.text);
        }
      }
    }
  }

  group('roll template → fixed 297 mm sheet', () {
    for (final seed in _seeds.entries) {
      for (final n in const [40, 120, 600]) {
        test(
          '${seed.key}, $n rows: paginated, complete, totals last',
          () async {
            final roll = await render(seed.value, n, _roll);
            expect(
              roll.pageCount,
              n <= 120 ? 1 : greaterThanOrEqualTo(1),
              reason: 'precondition: a roll is one page below the 3200 mm cap (kMaxContinuousPageMm)',
            );
            expect(
              clippedPts(roll),
              greaterThan(0),
              reason: 'precondition: the roll would be clipped on a sheet',
            );

            final sheet = await render(seed.value, n, _paginateOnly);
            expectComplete(sheet, n, sheet: true);
            // template width kept
            expect(
              sheet.pages.first.widthPts,
              closeTo(roll.pages.first.widthPts, 0.5),
            );
          },
          timeout: const Timeout(Duration(minutes: 5)),
        );
      }
    }
  });

  group('matched cases keep their behaviour', () {
    for (final n in const [40, 120, 600]) {
      test(
        'A4 template on A4 sheet, $n rows',
        () async {
          final sheet = await render(
            _a4Seed,
            n,
            const PrintTarget.sheet(_sheetMm, 'test'),
          );
          expectComplete(sheet, n, sheet: true);
          expect(sheet.pages.first.heightPts, closeTo(_sheetMm * _mmToPt, 0.5));
          // identical to the pre-fix output (sheet target does not touch A4)
          final before = await render(_a4Seed, n, _roll);
          expect(sheet.pageCount, before.pageCount);
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );

      test(
        '80mm thermal on a roll printer, $n rows: one continuous page',
        () async {
          final roll = await render(_seeds['80mm']!, n, _roll);
          expectComplete(roll, n, sheet: false);
          // a roll stays one continuous page up to the 3200 mm safety length (Windows DEVMODE short)
          for (final p in roll.pages) {
            expect(
              p.heightPts,
              lessThanOrEqualTo(kMaxContinuousPageMm * _mmToPt + 1),
            );
          }
          expect(roll.pageCount, n <= 120 ? 1 : greaterThan(1));
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );
    }

    test('short receipt on a sheet stays a single page', () async {
      final p = await render(_seeds['80mm']!, 3, _paginateOnly);
      expect(p.pageCount, 1);
      expect(clippedPts(p), 0);
    });
  });

  group('classified target drives the pagination (80mm template)', () {
    const n = 40;
    final seed = _seeds['80mm']!;

    for (final name in [
      'Generic / Text Only',
      'POS-80',
      'XP-80C',
      'EPSON TM-T20',
    ]) {
      test(
        '"$name": one page, all rows and totals',
        () async {
          final target = classifyPrintTarget(
            systemName: name,
            templateWidthMm: 80,
          );
          final probe = await render(seed, n, target);
          expect(probe.pageCount, 1);
          expectComplete(probe, n, sheet: false);
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }

    test(
      'print dialog + narrow template: one page',
      () async {
        final target = classifyPrintTarget(
          viaDialog: true,
          templateWidthMm: 80,
        );
        final probe = await render(seed, n, target);
        expect(probe.pageCount, 1);
        expectComplete(probe, n, sheet: false);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );

    for (final name in [
      'Microsoft Print To PDF',
      'HP LaserJet Pro',
      'Canon PIXMA G3411',
    ]) {
      test(
        '"$name": paginated sheets, nothing clipped',
        () async {
          // confirmed sheet: the library's A4 design is used (when present) and
          // paginated; either way no row may fall off the sheet.
          final target = classifyPrintTarget(
            systemName: name,
            templateWidthMm: 80,
          );
          final probe = await render(seed, n, target);
          expectComplete(probe, n, sheet: true);
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );
    }

    test(
      'profile 80mm + PDF name: still paginated (name wins)',
      () async {
        final target = classifyPrintTarget(
          systemName: 'Microsoft Print To PDF',
          profileWidthMm: 80,
          templateWidthMm: 80,
        );
        expectComplete(await render(seed, n, target), n, sheet: true);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );

    test(
      'profile width 210: paginated sheets',
      () async {
        final target = classifyPrintTarget(
          systemName: 'Printer A',
          profileWidthMm: 210,
          templateWidthMm: 80,
        );
        expectComplete(await render(seed, n, target), n, sheet: true);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });

  group('layout model', () {
    test('every sheet repeats the table header and holds whole rows', () async {
      final id = await db.importTemplateFromJson(
        await File('$kSeedDir/${_seeds['80mm']}').readAsString(),
      );
      final data = (await db.getTemplateWithData(id))!;
      final document = TemplateRenderPipeline.buildDocument(
        template: data.template,
        orderedElements: data.elements,
        tableSettings: data.tableSettings,
      );
      final rows =
          [
                for (var i = 0; i < 120; i++)
                  ['${i + 1}', rowMarker(i), '2', '1.00', '2.00'],
              ]
              .map(
                (r) => r.take(document.table!.visibleColumns.length).toList(),
              )
              .toList();
      const limit = _sheetMm - kSheetUnprintableMm;
      final pages = LayoutEngine.paginate(
        document: document,
        rows: rows,
        maxContinuousPageMm: limit,
      );

      expect(pages.length, greaterThan(1));
      final seen = <int>[];
      for (final p in pages) {
        expect(p.heightMm, lessThanOrEqualTo(limit + 0.001));
        // the last sheet may hold only the totals/payment/footer trailer
        if (p.tables.isEmpty) {
          expect(p.pageNumber, pages.length, reason: 'table-less page mid-way');
          continue;
        }
        expect(p.tables, hasLength(1));
        final t = p.tables.single;
        expect(
          t.headerHeightMm,
          greaterThan(0),
          reason: 'header missing on ${p.pageNumber}',
        );
        expect(t.headerCells, isNotEmpty);
        for (final r in t.rows) {
          seen.add(r.sourceIndex);
          expect(
            r.yMm + r.heightMm,
            lessThanOrEqualTo(p.heightMm),
            reason: 'row cut',
          );
        }
      }
      expect(seen, List.generate(120, (i) => i));
      // the default (no sheet) still produces one page for the same rows
      expect(
        LayoutEngine.paginate(document: document, rows: rows),
        hasLength(1),
      );
    });
  });
}
