// S-TAX: the phone cashier states `taxRate` per line exactly as the catalog
// (`GET /api/m1/pos/bootstrap`) carried it and never computes the company
// default. The host therefore publishes the ONE effective rate
// (`effectiveItemTaxRate`): exempt -> 0, else the item rate when > 0, else the
// company default. A taxable item whose own rate is 0 must come out as the
// default, never as 0.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/m1_pos_catalog_tax.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late HostFixture fixture;
  late LanDevice cashier;

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    final base = await host.serve();
    cashier = LanDevice(host.overHttp(base), 'tax-pos', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect(
      (await cashier.pair(offer.code, kind: 'pos', branchId: fixture.branch1))
          .status,
      200,
    );
    expect((await cashier.login('admin', kHostAdminPw)).status, 200);
  });

  tearDown(() async {
    await cashier.dispose();
    await host.close();
  });

  Future<int> add(String code, double rate, {bool exempt = false}) async {
    final id = await host.db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: code,
      taxRate: Value(rate),
    ));
    if (exempt) await host.db.setProductTaxExempt(id, true);
    return id;
  }

  Future<Map<String, Map<String, dynamic>>> catalogByCode() async {
    final res = await cashier.get('/api/m1/pos/bootstrap?pageSize=250');
    expect(res.status, 200, reason: '$res');
    return {
      for (final p in res.json['catalog'] as List)
        (p as Map<String, dynamic>)['code'] as String: p,
    };
  }

  test('zero-rate taxable item with a 14% default: catalog sends 14, '
      'a custom rate and exemption are kept', () async {
    await host.db.setSetting('pos_default_tax_rate', '0.14');
    await add('TX-ZERO', 0);
    await add('TX-OWN', 5);
    await add('TX-EXEMPT', 16, exempt: true);

    final c = await catalogByCode();
    expect((c['TX-ZERO']!['taxRate'] as num).toDouble(), closeTo(14, 1e-9));
    expect(c['TX-ZERO']!['taxExempt'], isFalse);
    expect((c['TX-OWN']!['taxRate'] as num).toDouble(), closeTo(5, 1e-9));
    expect((c['TX-EXEMPT']!['taxRate'] as num).toDouble(), 0);
    expect(c['TX-EXEMPT']!['taxExempt'], isTrue);
  });

  test('a zero company default keeps a zero-rate item at 0', () async {
    await host.db.setSetting('pos_default_tax_rate', '0');
    await add('TX-ZERO2', 0);
    final c = await catalogByCode();
    expect((c['TX-ZERO2']!['taxRate'] as num).toDouble(), 0);
  });

  // The same helper feeds the catalog AND the repricing of a restored hold
  // (`api_routes_m1_pos_holds_pricing.dart`), so a held line never carries the
  // raw product rate the sale guard no longer accepts.
  test('m1PosCatalogTaxRates: default for a zero-rate taxable item, 0 for an '
      'exempt one, own rate kept', () async {
    await host.db.setSetting('pos_default_tax_rate', '0.14');
    final zero = await add('H-ZERO', 0);
    final own = await add('H-OWN', 5);
    final exempt = await add('H-EX', 16, exempt: true);
    final products = [
      for (final id in [zero, own, exempt]) (await host.db.getProductById(id))!,
    ];
    final rates = await m1PosCatalogTaxRates(host.db, products, {exempt});
    expect(rates[zero], closeTo(14, 1e-9));
    expect(rates[own], closeTo(5, 1e-9));
    expect(rates[exempt], 0);
  });}
