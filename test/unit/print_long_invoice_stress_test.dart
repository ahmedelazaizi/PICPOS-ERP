// Owner requirement: a printed invoice must flow down to the end of its design,
// never limited to a fixed number of rows. A4/A5 paginate; thermal rolls grow.
//
// Drives the real path: TemplatedInvoiceService.printWithTemplate →
// TemplateRenderPipeline → LayoutEngine → paint plan → PdfPainter → pdf bytes,
// then reads the bytes back with the PDF probe.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/printing/layout_engine.dart' show kMaxContinuousPageMm;

import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';

const rowCounts = [1, 5, 40, 120, 600];

/// Ready sales-invoice seeds. Paged: A4/A5. Continuous: thermal rolls.
const pagedSeeds = [
  'a4_sales_tax_invoice.json',
  'a5_sales_tax_invoice.json',
  'a4_commercial.json',
  'a4_professional.json',
];
const thermalSeeds = [
  'thermal58_quick_sale.json',
  'thermal80_quick_sale.json',
  'thermal_classic.json',
  'thermal_comprehensive.json',
  'thermal_modern.json',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUpAll(() => db = AppDatabase.forTesting());
  tearDownAll(() => db.close());

  for (final style in <String, Map<String, dynamic>>{
    'as shipped': const {},
    'autoRowHeight': const {'autoRowHeight': true},
  }.entries) {
    group('long invoices (${style.key})', () {
      for (final seed in [...pagedSeeds, ...thermalSeeds]) {
        final thermal = thermalSeeds.contains(seed);
        // v1 seeds (a4_commercial / a4_professional) carry no `style` block.
        final legacy = seed == 'a4_commercial.json' || seed == 'a4_professional.json';
        if (legacy && style.value.isNotEmpty) continue;
        group(seed, () {
          final heights = <int, double>{};
          for (final n in rowCounts) {
            test('$n rows: complete, ordered, totals after the last row', () async {
              final items = stressItems(n);
              final probe = probePdf(
                await renderSeedInvoice(
                  db,
                  seed,
                  items,
                  tableStyle: style.value,
                ),
              );

              // every row exactly once (found by its unique price), in order
              final runs = priceRuns(probe, n);
              final perRow = <int, int>{};
              for (final r in runs) {
                perRow[r.index] = (perRow[r.index] ?? 0) + 1;
              }
              expect(
                perRow.keys.toSet(),
                {for (var i = 0; i < n; i++) i},
                reason: 'rows lost',
              );
              expect(perRow.values.every((c) => c == 1), isTrue);
              final ordered = [...runs]
                ..sort((a, b) {
                  final byPage = a.page.compareTo(b.page);
                  return byPage != 0 ? byPage : b.y.compareTo(a.y);
                });
              expect(
                [for (final r in ordered) r.index],
                List.generate(n, (i) => i),
                reason: 'rows out of order',
              );

              // pagination model
              if (thermal) {
                // A roll is one continuous page; it only continues on a second
                // page past the PDF safety length (never by dropping rows).
                for (final p in probe.pages) {
                  expect(p.heightPts, lessThanOrEqualTo(kMaxContinuousPageMm * 72 / 25.4 + 1));
                }
                // kMaxContinuousPageMm went 5000 → 3200 (Windows DEVMODE
                // paper length is a `short` in 0.1 mm). With autoRowHeight and
                // the stress long names, thermal_comprehensive needs ~80 mm a
                // row, so 40 rows (~3300 mm) now legitimately continue on a
                // 2nd page; the one-page pin keeps to the rows that fit.
                if (n <= 5) expect(probe.pageCount, 1, reason: 'a roll is one page');
                if (n == 40 && probe.pageCount > 1) {
                  expect(probe.pages.first.heightPts,
                      greaterThan(0.9 * kMaxContinuousPageMm * 72 / 25.4),
                      reason: 'a roll only breaks when the first page is full');
                }
                heights[n] = probe.pages.fold(0.0, (s, p) => s + p.heightPts);
              } else if (n == 1) {
                expect(probe.pageCount, 1);
              } else if (n >= 40) {
                expect(probe.pageCount, greaterThan(1));
              }

              // grand total printed after the last row
              final total = itemsSubtotal(items) - 5 + 20;
              final totals = numberRuns(probe, total);
              expect(totals, isNotEmpty, reason: 'grand total not printed');
              final last = ordered.last;
              for (final t in totals) {
                expect(
                  t.page > last.page || (t.page == last.page && t.y < last.y),
                  isTrue,
                  reason: 'total printed above/over the last row',
                );
              }

              // nothing outside its page
              for (final p in probe.pages) {
                for (final t in p.texts) {
                  expect(t.y, inInclusiveRange(0, p.heightPts), reason: t.text);
                  expect(t.x, inInclusiveRange(-1, p.widthPts + 1));
                }
              }
            }, timeout: const Timeout(Duration(minutes: 5)));
          }

          if (thermal) {
            test('roll height grows with the row count (no cap)', () {
              final ns = heights.keys.toList()..sort();
              expect(ns, rowCounts);
              for (var i = 1; i < ns.length; i++) {
                expect(
                  heights[ns[i]]!,
                  greaterThan(heights[ns[i - 1]]!),
                  reason: 'no growth from ${ns[i - 1]} to ${ns[i]} rows',
                );
              }
            });
          }
        });
      }
    });
  }
}
