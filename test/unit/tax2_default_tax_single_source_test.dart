// S-TAX-2 · ت-3 — ONE source for the company default tax rate.
//
// Every reader (the host guard / totals, the phone catalog, the desktop POS
// provider, the cloud export, and — by source — the sales-invoice form, the rep
// document poster) must answer the same figure for every
// combination of the two stored keys. `pos_default_tax_rate` is the reference;
// `tax_rate` is a mirror that is never read.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/default_tax_rate.dart';
import 'package:picpos_erp/services/api/m1_pos_catalog_tax.dart';
import 'package:picpos_erp/services/api/server_totals_guard.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_master_exporter.dart';

/// The rule stated independently of the implementation.
double oracle(String? pos) {
  final v = pos == null ? null : double.tryParse(pos.trim());
  return (v != null && v.isFinite && v >= 0) ? v * 100 : 16.0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const posValues = <String?>[null, '0.14', '0', '0.075', 'abc', '', '-1'];
  const mirrorValues = <String?>[null, '14', '16', '0', '5'];

  for (final pos in posValues) {
    for (final mirror in mirrorValues) {
      test('pos_default_tax_rate=$pos tax_rate=$mirror: every reader agrees',
          () async {
        final db = AppDatabase.forTesting();
        final container = ProviderContainer(
            overrides: [databaseProvider.overrideWithValue(db)]);
        addTearDown(() async {
          container.dispose();
          await db.close();
        });
        if (pos != null) await db.setSetting('pos_default_tax_rate', pos);
        if (mirror != null) await db.setSetting('tax_rate', mirror);
        final expected = oracle(pos);

        expect(await readDefaultTaxPercent(db.getSettingValue),
            closeTo(expected, 1e-9),
            reason: 'central function');
        expect(await serverDefaultTaxPercent(db), closeTo(expected, 1e-9),
            reason: 'host guard / totals');
        expect(await container.read(posDefaultTaxPercentProvider.future),
            closeTo(expected, 1e-9),
            reason: 'desktop POS provider');
        expect(
            (await container.read(posDefaultTaxRateProvider.future)) * 100,
            closeTo(expected, 1e-9),
            reason: 'desktop POS provider (fraction)');

        // Phone catalog: an unexempt product with no own rate carries it.
        final pid = await db.insertProduct(ProductsCompanion.insert(
            code: 'SRC-${pos}_$mirror', name: 'src'));
        final product = (await db.getProductsByIds([pid]))[pid]!;
        final catalog = await m1PosCatalogTaxRates(db, [product], const {});
        expect(catalog[pid], closeTo(expected, 1e-9), reason: 'phone catalog');

        // Cloud export (feeds companies.default_tax_rate and the rep phone).
        final export = await CloudMasterExporter(db).build();
        final company = export['company']! as Map<String, Object?>;
        expect(company['defaultTaxRate'], closeTo(expected, 1e-9),
            reason: 'cloud master export');
      });
    }
  }

  test('no reader looks at the legacy `tax_rate` key any more', () {
    final offenders = <String>[];
    for (final f in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      final src = f.readAsStringSync();
      if (RegExp(r'''getSettingValue\(\s*['"]tax_rate['"]''').hasMatch(src) ||
          RegExp(r'''getSetting\(\s*['"]tax_rate['"]''').hasMatch(src)) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty);
  });

  test('the form, the rep poster and the export call the one '
      'function; the settings save mirrors tax_rate', () {
    String read(String p) => File(p).readAsStringSync();
    for (final p in const [
      'lib/presentation/sales_invoices_picpos/screens/sales_invoice_save_edit.dart',
      'lib/services/cloud_sync/cloud_document_poster.dart',
      'lib/services/cloud_sync/cloud_master_exporter.dart',
      'lib/services/api/server_totals_guard.dart',
      'lib/data/providers/settings_providers.dart',
    ]) {
      expect(read(p), anyOf(contains('readDefaultTaxPercent'),
          contains('readDefaultTaxFraction')),
          reason: p);
    }
    final save =
        read('lib/presentation/widgets/settings/pos_settings_widget_storage.dart');
    expect(save, contains("'tax_rate'"));
    expect(save, contains("'pos_default_tax_rate'"));
  });
}
