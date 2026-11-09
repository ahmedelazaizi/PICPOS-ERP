// Server side of the phone cashier barcode flow, over real HTTP, with 1500+
// products: the paged M1 bootstrap (what fills the phone's list and offline
// cache) and the live `/api/products/barcode` lookup.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/constants/app_constants.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/lan_host_harness.dart';

const _total = 1500;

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
    await host.db.batch((b) {
      b.insertAll(host.db.products, [
        for (var i = 1; i <= _total; i++)
          ProductsCompanion.insert(
            code: 'SC$i',
            name: 'Scale product $i',
            barcode: Value('${200000 + i}'),
            salePrice: const Value(10),
          ),
      ]);
    });
    final base = await host.serve();
    cashier = LanDevice(host.overHttp(base), 'scale-pos', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await cashier.pair(offer.code, kind: 'pos', branchId: fixture.branch1)).status, 200);
    expect((await cashier.login('admin', kHostAdminPw)).status, 200);
  });

  tearDown(() async {
    await cashier.dispose();
    await host.close();
  });

  Future<int> productId(String code) async => (await (host.db.select(host.db.products)
            ..where((p) => p.code.equals(code)))
          .getSingle())
      .id;

  test('bootstrap pages, followed to the end, deliver every product exactly once',
      () async {
    final seen = <int>[];
    var page = 0;
    Map<String, dynamic> body;
    do {
      final res = await cashier.get('/api/m1/pos/bootstrap?page=$page&pageSize=250');
      expect(res.status, 200, reason: '$res');
      body = res.json;
      seen.addAll([for (final p in body['catalog'] as List) p['id'] as int]);
      page++;
    } while (body['hasMore'] == true && page < 50);

    final expected = (await host.db.select(host.db.products).get())
        .where((p) => p.isActive)
        .map((p) => p.id)
        .toList();
    expect(seen.length, expected.length, reason: 'no row skipped or repeated');
    expect(seen.toSet(), expected.toSet());
    expect(expected.length, greaterThanOrEqualTo(_total));
  });

  test('hasMore is false exactly on the last page', () async {
    final all = (await host.db.select(host.db.products).get()).where((p) => p.isActive).length;
    final lastPage = (all - 1) ~/ 250;
    final last = await cashier.get('/api/m1/pos/bootstrap?page=$lastPage&pageSize=250');
    final beforeLast = await cashier.get('/api/m1/pos/bootstrap?page=${lastPage - 1}&pageSize=250');
    expect(last.json['hasMore'], isFalse);
    expect(beforeLast.json['hasMore'], isTrue);
  });

  test('the phone catalog finds a product past page one by its barcode', () async {
    final first = M1PosBootstrap.fromJson(
      (await cashier.get('/api/m1/pos/bootstrap')).json.cast<String, Object?>(),
    );
    expect(first.catalog.hasMore, isTrue, reason: 'one default page is not the catalog');
    expect(first.catalog.findByBarcode('${200000 + 1450}'), isNull);

    final items = <Map<String, Object?>>[];
    var page = 0;
    bool more;
    do {
      final res = await cashier.get('/api/m1/pos/bootstrap?page=$page&pageSize=250');
      final p = M1PosBootstrap.fromJson(res.json.cast<String, Object?>());
      items.addAll(p.catalog.items);
      more = p.catalog.hasMore;
      page++;
    } while (more);
    final full = M1PosCatalogPage(items: items, page: 0, pageSize: items.length, hasMore: false);

    final hit = full.findByBarcode('${200000 + 1450}\r\n');
    expect(hit?['id'], await productId('SC1450'));
  });

  group('/api/products/barcode', () {
    Future<Map<String, dynamic>> lookup(String barcode) async {
      final res = await cashier.get('/api/products/barcode?barcode=${Uri.encodeQueryComponent(barcode)}');
      expect(res.status, 200, reason: '$res');
      return res.json;
    }

    test('exact primary barcode of a late product, with scanner CR/LF and spaces', () async {
      final out = await lookup(' ${200000 + 1499}\r\n');
      expect(out['found'], isTrue);
      expect(out['product']['id'], await productId('SC1499'));
    });

    test('Arabic-Indic digits are converted', () async {
      final out = await lookup('٢٠١٤٠٠'); // 201400
      expect(out['product']['id'], await productId('SC1400'));
    });

    test('alternate and unit barcodes resolve to their product', () async {
      final alt = await productId('SC1300');
      await host.db.insertProductBarcode(alt, 'ALT-S-1300');
      final unit = await productId('SC1200');
      await host.db.into(host.db.productUnits).insert(ProductUnitsCompanion.insert(
            productId: unit,
            unitName: 'carton',
            barcode: const Value('CTN-S-1200'),
          ));

      expect((await lookup('ALT-S-1300'))['product']['id'], alt);
      expect((await lookup('CTN-S-1200'))['product']['id'], unit);
    });

    test('an inactive product sharing an alternate barcode does not hide the active one', () async {
      final inactive = await productId('SC20');
      final active = await productId('SC1450');
      await host.db.insertProductBarcode(inactive, 'SHARED-S');
      await host.db.insertProductBarcode(active, 'SHARED-S');
      await (host.db.update(host.db.products)..where((p) => p.id.equals(inactive)))
          .write(const ProductsCompanion(isActive: Value(false)));

      expect((await lookup('SHARED-S'))['product']['id'], active);
    });

    test('unknown barcode answers found:false and blank barcode is a 400', () async {
      expect((await lookup('000000000'))['found'], isFalse);
      final blank = await cashier.get('/api/products/barcode?barcode=%0D%0A');
      expect(blank.status, 400);
    });
  });
}
