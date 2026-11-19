// DEFECT-094: M1 sale must honour a requested warehouse inside the user's
// scope (preview and create share the choice) and never leave that scope.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late HostFixture fixture;
  final devices = <LanDevice>[];

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
  });
  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  test(
    'requested in-scope warehouse is used by preview and create; '
    'out-of-scope warehouse is never used',
    () async {
      final base = await host.serve();
      final wh1 = (await host.db.select(host.db.warehouses).get())
          .firstWhere((w) => w.branchId == fixture.branch1)
          .id;
      Future<int> addWarehouse(String name) => host.db
          .into(host.db.warehouses)
          .insert(WarehousesCompanion.insert(
            name: name,
            branchId: Value(fixture.branch1),
          ));
      final wh2 = await addWarehouse('M1 second warehouse');
      final wh3 = await addWarehouse('M1 out-of-scope warehouse');
      // The user (admin = id 1) may sell from the first two warehouses only.
      await host.db.setUserWarehouseAccess(1, [wh1, wh2]);

      final cashRow = (await host.db.select(host.db.safes).get())
          .firstWhere((s) => s.safeType == 'cash' && s.isActive);
      await (host.db.update(host.db.safes)
            ..where((s) => s.id.equals(cashRow.id)))
          .write(SafesCompanion(branchId: Value(fixture.branch1)));
      final productId = await host.db.insertProduct(ProductsCompanion.insert(
        code: 'M1-WH-SCOPE',
        name: 'Stocked in second warehouse',
        salePrice: const Value(100),
        costPrice: const Value(60),
        warehouseId: Value(wh2),
        trackInventory: const Value(true),
      ));
      await host.db.adjustStock(
        productId: productId,
        warehouseId: wh2,
        quantity: 5,
        type: 'in',
        unitCost: 60,
      );

      final cashier = LanDevice(host.overHttp(base), 'm1-wh-scope', rolesFrom: host.db);
      devices.add(cashier);
      final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
      expect((await cashier.pair(offer.code, kind: 'pos', branchId: fixture.branch1)).status, 200);
      expect((await cashier.login('admin', kHostAdminPw)).status, 200);

      Map<String, dynamic> sale(String gid, int warehouseId) => {
            'globalId': gid,
            'warehouseId': warehouseId,
            'subtotal': 100.0,
            'discount': 0.0,
            'tax': 0.0,
            'total': 100.0,
            'paid': 100.0,
            'paymentMethod': 'cash',
            'cashSafeId': cashRow.id,
            'cashAmount': 100.0,
            'items': [
              {
                'productId': productId,
                'quantity': 1.0,
                'unitPrice': 100.0,
                'costPrice': 60.0,
                'quantityInBase': 1.0,
              },
            ],
          };
      Future<List<StockMovement>> saleMovements() =>
          (host.db.select(host.db.stockMovements)
                ..where((m) => m.movementType.equals('sale')))
              .get();

      // Requested warehouse is in the user's scope: preview then create work.
      final body = sale('m1-wh-scope-ok', wh2);
      final preview = await cashier.post('/api/m1/pos/sales', {...body, 'dryRun': true});
      expect(preview.status, 200, reason: '$preview');
      final created = await cashier.post('/api/m1/pos/sales', body);
      expect(created.status, 200, reason: '$created');
      final movements = await saleMovements();
      expect(movements, hasLength(1));
      expect(movements.single.warehouseId, wh2);
      expect(movements.single.quantity, -1);

      // A warehouse outside the user's scope is ignored (never used).
      final denied = await cashier.post('/api/m1/pos/sales', sale('m1-wh-scope-out', wh3));
      expect(denied.status, isNot(200), reason: '$denied');
      expect((await saleMovements()).where((m) => m.warehouseId == wh3), isEmpty);
      expect((await host.db.select(host.db.salesInvoices).get()), hasLength(1));
    },
  );
}
