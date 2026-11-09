// G4: `autoRowHeight` / `itemLayout: stacked` keep a 90-character Arabic item
// name whole on paper (the `pdf` package silently drops text lines that do not
// fit a fixed-height box), and absent => the historic output.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/long_invoice_harness.dart';
import '../helpers/pdf_probe.dart';
import 'print_long_invoice_stress_test.dart' show pagedSeeds, thermalSeeds;

/// Seeds that carry a `tableSettings.style` block (the v1 ones do not).
final _styled = [
  ...pagedSeeds,
  ...thermalSeeds,
].where((s) => s != 'a4_commercial.json' && s != 'a4_professional.json');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  setUpAll(() => db = AppDatabase.forTesting());
  tearDownAll(() => db.close());

  Future<PdfProbe> render(
    String seed,
    int n,
    Map<String, dynamic> style,
  ) async => probePdf(
    await renderSeedInvoice(db, seed, stressItems(n), tableStyle: style),
  );

  for (final seed in _styled) {
    for (final (label, style) in <(String, Map<String, dynamic>)>[
      ('autoRowHeight', {'autoRowHeight': true}),
      (
        'autoRowHeight + stacked',
        {'autoRowHeight': true, 'itemLayout': 'stacked'},
      ),
    ]) {
      if (label.contains('stacked') && !thermalSeeds.contains(seed)) continue;
      test('$seed [$label]: every name keeps its first and last word', () async {
        const n = 12;
        final counts = markerCounts(await render(seed, n, style));
        for (var i = 0; i < n; i++) {
          expect(counts[rowMarker(i)], 1, reason: 'start of row $i lost');
          expect(counts[rowEndMarker(i)], 1, reason: 'end of row $i clipped');
        }
      });
    }
  }

  test('a taller name makes a taller row; a short name keeps min height', () async {
    const seed = 'thermal80_quick_sale.json';
    final items = [
      {...stressItems(1)[0]},
      {...stressItems(2)[1], 'name': 'R0002 E0002'},
    ];
    final probe = probePdf(
      await renderSeedInvoice(db, seed, items, tableStyle: {'autoRowHeight': true}),
    );
    final rows = priceRuns(probe, 2)..sort((a, b) => b.y.compareTo(a.y));
    final pitchLong = rows[0].y - rows[1].y;
    final probeShort = probePdf(
      await renderSeedInvoice(
        db,
        seed,
        stressItems(2, longNames: false),
        tableStyle: {'autoRowHeight': true},
      ),
    );
    final short = priceRuns(probeShort, 2)..sort((a, b) => b.y.compareTo(a.y));
    expect(pitchLong, greaterThan(short[0].y - short[1].y + 5));
  });

  test('Latin sentences and one unbroken 70-character token also stay whole', () async {
    const latin =
        'Extra Virgin Olive Oil Cold Pressed Premium Quality Imported From Spain 1L';
    final unbroken = 'X' * 70;
    for (final seed in ['a4_sales_tax_invoice.json', 'thermal80_quick_sale.json']) {
      final items = [
        for (var i = 0; i < 4; i++)
          {
            ...stressItems(4)[i],
            'name': '${rowMarker(i)} ${i.isEven ? latin : unbroken} ${rowEndMarker(i)}',
          },
      ];
      final probe = probePdf(
        await renderSeedInvoice(db, seed, items, tableStyle: {'autoRowHeight': true}),
      );
      final counts = markerCounts(probe);
      for (var i = 0; i < 4; i++) {
        expect(counts[rowMarker(i)], 1, reason: '$seed start of row $i');
        expect(counts[rowEndMarker(i)], 1, reason: '$seed end of row $i');
      }
    }
  });
  test('absent flags print exactly as before (default style)', () async {
    for (final seed in _styled) {
      final plain = probePdf(await renderSeedInvoice(db, seed, stressItems(6)));
      final explicitOff = probePdf(
        await renderSeedInvoice(
          db,
          seed,
          stressItems(6),
          tableStyle: {'autoRowHeight': false, 'itemLayout': 'table'},
        ),
      );
      expect(explicitOff.fingerprint(), plain.fingerprint(), reason: seed);
    }
  });
}
