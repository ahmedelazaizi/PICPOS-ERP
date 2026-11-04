import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  late LanHost host;
  late HostFixture fixture;
  final devices = <LanDevice>[];

  LanDevice device(String id, String base) {
    final d = LanDevice(host.overHttp(base), id, rolesFrom: host.db);
    devices.add(d);
    return d;
  }

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    await (host.db.update(host.db.users)
          ..where((u) => u.id.equals(fixture.cashierId)))
        .write(const UsersCompanion(forcePasswordChange: Value(false)));
    await host.db.setUserBranchAccess(fixture.outsiderId, [fixture.branch1]);
    await (host.db.update(host.db.users)
          ..where((u) => u.id.equals(fixture.outsiderId)))
        .write(const UsersCompanion(forcePasswordChange: Value(false)));
  });
  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  test(
    'M1 cash sale delegates atomically and idempotent retry writes once',
    () async {
      final base = await host.serve();
      final warehouse = (await host.db.select(host.db.warehouses).get())
          .firstWhere((w) => w.branchId == fixture.branch1);
      final safeRows = await host.db.select(host.db.safes).get();
      final initialSafe = safeRows.firstWhere(
        (s) => s.safeType == 'cash' && s.isActive,
      );
      await (host.db.update(host.db.safes)
            ..where((s) => s.id.equals(initialSafe.id)))
          .write(SafesCompanion(branchId: Value(fixture.branch1)));
      final safe =
          (await host.db.select(host.db.safes)
                ..where((s) => s.id.equals(initialSafe.id)))
              .getSingle();
      final safeData = await safe;
      final productId = await host.db.insertProduct(
        ProductsCompanion.insert(
          code: 'M1-CASH-1',
          name: 'M1 cash product',
          salePrice: const Value(100),
          costPrice: const Value(60),
          warehouseId: Value(warehouse.id),
          trackInventory: const Value(true),
        ),
      );
      await host.db.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantity: 5,
        type: 'in',
        unitCost: 60,
      );
      final cashier = device('m1-sale-pos', base);
      final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
      expect(
        (await cashier.pair(
          offer.code,
          kind: 'pos',
          branchId: fixture.branch1,
        )).status,
        200,
      );
      expect((await cashier.login('admin', kHostAdminPw)).status, 200);
      final sale = {
        'globalId': 'm1-cash-sale-1',
        'userId': fixture.cashierId,
        'branchId': fixture.branch2,
        'warehouseId': -777,
        'subtotal': 200.0,
        'discount': 0.0,
        'tax': 0.0,
        'total': 200.0,
        'paid': 200.0,
        'paymentMethod': 'cash',
        'cashSafeId': safeData.id,
        'cashAmount': 200.0,
        'items': [
          {
            'productId': productId,
            'quantity': 2.0,
            'unitPrice': 100.0,
            'total': 200.0,
            'costPrice': 60.0,
            'quantityInBase': 1.0,
          },
        ],
      };
      final preview = await cashier.post('/api/m1/pos/sales', {
        ...sale,
        'dryRun': true,
      });
      expect(preview.status, 200, reason: '$preview');
      expect(preview.json['total'], 200);
      expect(await host.db.select(host.db.salesInvoices).get(), isEmpty);
      final first = await host.direct('POST', '/api/m1/pos/sales', {
        ...cashier.headers(),
        'x-idempotency-key': 'm1-attempt-1',
      }, jsonEncode(sale));
      expect(first.status, 200, reason: '$first');
      final invoiceId = first.json['serverId'] as int;
      expect(first.json['receipt']['invoiceNumber'], isNotEmpty);
      expect(first.json['receipt']['items'], hasLength(1));
      expect(first.json['receipt']['paid'], 200);
      final retry = await host.direct('POST', '/api/m1/pos/sales', {
        ...cashier.headers(),
        'x-idempotency-key': 'm1-attempt-1',
      }, jsonEncode(sale));
      expect(retry.status, 200, reason: '$retry');
      expect((await host.db.select(host.db.salesInvoices).get()).length, 1);
      final invoice = await host.db.getSalesInvoiceById(invoiceId);
      expect(invoice?.userId, 1);
      expect(invoice?.branchId, fixture.branch1);
      expect(
        (await (host.db.select(
          host.db.products,
        )..where((p) => p.id.equals(productId))).getSingle()).currentStock,
        3,
      );
      expect(
        (await (host.db.select(
          host.db.safes,
        )..where((s) => s.id.equals(safeData.id))).getSingle()).balance,
        200,
      );
      final debit = await host.db
          .customSelect(
            'select coalesce(sum(debit),0) as n from journal_entry_lines',
          )
          .getSingle();
      final credit = await host.db
          .customSelect(
            'select coalesce(sum(credit),0) as n from journal_entry_lines',
          )
          .getSingle();
      expect(debit.data['n'], credit.data['n']);
      final bankSafeId = await host.db
          .into(host.db.safes)
          .insert(
            SafesCompanion.insert(
              name: 'M1 bank',
              safeType: const Value('bank'),
              branchId: Value(fixture.branch1),
            ),
          );
      final mixed = await host.direct(
        'POST',
        '/api/m1/pos/sales',
        {...cashier.headers(), 'x-idempotency-key': 'm1-mixed-1'},
        jsonEncode({
          ...sale,
          'globalId': 'm1-mixed-1',
          'subtotal': 100.0,
          'total': 100.0,
          'paid': 100.0,
          'paymentMethod': 'multiple',
          'cashAmount': 50.0,
          'bankAmount': 50.0,
          'bankSafeId': bankSafeId,
          'items': [
            {
              'productId': productId,
              'quantity': 1.0,
              'unitPrice': 100.0,
              'total': 100.0,
              'costPrice': 60.0,
              'quantityInBase': 1.0,
            },
          ],
        }),
      );
      expect(mixed.status, 200, reason: '$mixed');
      expect(mixed.json['receipt']['paid'], 100);
      expect((await host.db.select(host.db.salesInvoices).get()).length, 2);
      expect(
        (await (host.db.select(
          host.db.safes,
        )..where((s) => s.id.equals(safeData.id))).getSingle()).balance,
        250,
      );
      expect(
        (await (host.db.select(
          host.db.safes,
        )..where((s) => s.id.equals(bankSafeId))).getSingle()).balance,
        50,
      );
      final shortage = await host.direct(
        'POST',
        '/api/m1/pos/sales',
        {...cashier.headers(), 'x-idempotency-key': 'm1-shortage-1'},
        jsonEncode({
          ...sale,
          'globalId': 'm1-shortage-1',
          'subtotal': 400.0,
          'total': 400.0,
          'paid': 400.0,
          'cashAmount': 400.0,
          'items': [
            {
              'productId': productId,
              'quantity': 4.0,
              'unitPrice': 100.0,
              'total': 400.0,
              'costPrice': 60.0,
              'quantityInBase': 1.0,
            },
          ],
        }),
      );
      expect(shortage.status, 422, reason: '$shortage');
      expect(
        shortage.json['code'] ?? shortage.json['error'],
        'INSUFFICIENT_STOCK',
      );
      expect((await host.db.select(host.db.salesInvoices).get()).length, 2);
    },
  );

  test(
    'paired cashier receives branch-scoped bootstrap; mirror is denied',
    () async {
      final foreignWarehouse = await host.db.into(host.db.warehouses).insert(
        WarehousesCompanion.insert(name: 'Branch 2 warehouse', branchId: Value(fixture.branch2)),
      );
      await host.db.insertProduct(ProductsCompanion.insert(
        code: 'FOREIGN-CATALOG-1', name: 'Foreign branch product',
        warehouseId: Value(foreignWarehouse),
      ));
      final base = await host.serve();
      final cashier = device('m1-pos', base);
      final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
      expect(
        (await cashier.pair(
          offer.code,
          kind: 'pos',
          branchId: fixture.branch1,
        )).status,
        200,
      );
      final unprivileged = await cashier.login(
        'outsider',
        HostFixture.outsiderPw,
      );
      expect(unprivileged.status, 403);
      expect(unprivileged.json['error'], contains('pos_access_denied'));
      expect((await cashier.login('admin', kHostAdminPw)).status, 200);
      final bootstrap = await cashier.get(
        '/api/m1/pos/bootstrap?page=0&pageSize=10',
      );
      expect(bootstrap.status, 200, reason: '$bootstrap');
      expect(bootstrap.json['branch']['id'], fixture.branch1);
      expect(bootstrap.json['user']['id'], 1);
      expect((bootstrap.json['catalog'] as List).any((p) => p['code'] == 'FOREIGN-CATALOG-1'), isFalse);

      final mirror = device('m1-mirror', base);
      final mirrorOffer = await host.issue(kind: 'mirror');
      expect((await mirror.pair(mirrorOffer.code, kind: 'mirror')).status, 200);
      expect((await mirror.login('admin', kHostAdminPw)).status, 200);
      expect((await mirror.get('/api/m1/pos/bootstrap')).status, 403);

      final warehouse = device('m1-warehouse', base);
      final warehouseOffer = await host.issue(
        kind: 'warehouse',
        branchId: fixture.branch1,
        fingerprint:
            'aa11bb22cc33dd44ee55ff6600778899aa11bb22cc33dd44ee55ff6600778899',
      );
      expect(
        (await warehouse.pair(
          warehouseOffer.code,
          kind: 'warehouse',
          branchId: fixture.branch1,
        )).status,
        200,
      );
      expect((await warehouse.get('/api/m1/pos/bootstrap')).status, 403);
    },
  );
}
