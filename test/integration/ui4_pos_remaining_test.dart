// UI-4: «المتبقي» لفاتورة محفوظة على جهاز الكاشير هو المتبقي المفتوح، لا
// total − paid.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => HttpOverrides.global = null);
  late LanHost host;
  late HostFixture fixture;
  late LanDevice pos;

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    final base = await host.serve();
    pos = LanDevice(host.overHttp(base), 'ui4-pos', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect(
        (await pos.pair(offer.code, kind: 'pos', branchId: fixture.branch1))
            .status,
        200);
    expect((await pos.login('admin', kHostAdminPw)).status, 200);
  });
  tearDown(() async {
    await pos.dispose();
    await host.close();
  });

  test('البحثُ وإعادةُ إرسال البيعة يعيدان المتبقي المفتوح', () async {
    final warehouse = (await host.db.select(host.db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1);
    final productId = await host.db.insertProduct(ProductsCompanion.insert(
      code: 'UI4-REM',
      name: 'UI4 product',
      salePrice: const Value(10.125),
      costPrice: const Value(6),
      warehouseId: Value(warehouse.id),
      trackInventory: const Value(true),
    ));
    await host.db.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantity: 5,
      type: 'in',
      unitCost: 6,
    );
    final customer = await host.db.into(host.db.parties).insert(
        PartiesCompanion.insert(
            name: 'عميل آجل', isCustomer: const Value(true)));
    final sale = <String, dynamic>{
      'globalId': 'ui4-credit-sale',
      'customerId': customer,
      'subtotal': 10.125,
      'discount': 0.0,
      'tax': 0.0,
      'total': 10.125,
      'paid': 0.0,
      'paymentMethod': 'credit',
      'items': [
        {
          'productId': productId,
          'quantity': 1.0,
          'unitPrice': 10.125,
          'total': 10.125,
          'costPrice': 6.0,
          'quantityInBase': 1.0,
        },
      ],
    };
    final created = await pos.post('/api/m1/pos/sales', sale);
    expect(created.status, 200, reason: '$created');
    expect(created.json['receipt']['remaining'], 10.125);

    // تقريبٌ على الفاتورة يُنقص المفتوحَ دون أن يمسّ total أو paid.
    final id = created.json['serverId'] as int;
    await (host.db.update(host.db.salesInvoices)
          ..where((i) => i.id.equals(id)))
        .write(const SalesInvoicesCompanion(
            roundingAdjustment: Value(0.125)));

    final lookup =
        await pos.get('/api/m1/pos/invoices/lookup?globalId=ui4-credit-sale');
    expect(lookup.status, 200, reason: '$lookup');
    expect(lookup.json['remaining'], 10);

    final retry = await pos.post('/api/m1/pos/sales', sale);
    expect(retry.status, 200, reason: '$retry');
    expect(retry.json['serverId'], id);
    expect(retry.json['receipt']['remaining'], 10);
  });
}
