// SEC-SYNC: cost, salaries and secret settings must not leave the host for a
// caller that may not read them, and a client that receives a row without them
// must keep what it already holds.
//
// Cost: only a `client` device (or an unkinded LAN pairing) with a user session.
// Salaries: only a user holding an HR/payroll code, whatever the device.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/confidential_read_policy.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/sync/strategies/inventory_balance_sync_strategy.dart';
import 'package:picpos_erp/services/sync/strategies/product_batch_sync_strategy.dart';
import 'package:picpos_erp/services/sync/strategies/purchase_order_sync_strategy.dart';

import '../scenarios/scenario_world.dart';

const _admin = 1;

typedef _Caller = ({String label, int? user, String? kind});

void main() {
  late ScenarioWorld w;
  late shelf.Handler router;
  late int productId;
  late int supplierId;
  late int payrollUser;
  late int orderId;

  setUp(() async {
    w = await ScenarioWorld.create();
    productId = await w.addProduct('S3-1', price: 20, cost: 7, stock: 50);
    await w.db.into(w.db.productUnits).insert(ProductUnitsCompanion.insert(
          productId: productId,
          unitName: 'كرتون',
          costPrice: const Value(70),
        ));
    await w.sell([w.line(productId, 1, 20)]);

    supplierId = await w.addSupplier('مورد');
    final invoiceId =
        await w.db.into(w.db.purchaseInvoices).insert(
              PurchaseInvoicesCompanion.insert(
                invoiceNumber: 'P-S3',
                supplierId: supplierId,
                warehouseId: w.warehouseId,
                invoiceDate: DateTime(2026, 1, 1),
              ),
            );
    await w.db.into(w.db.purchaseInvoiceItems).insert(
          PurchaseInvoiceItemsCompanion.insert(
            invoiceId: invoiceId,
            productId: productId,
            quantity: 2,
            unitCost: 7,
            total: 14,
          ),
        );
    orderId = await w.db.into(w.db.purchaseOrders).insert(
          PurchaseOrdersCompanion.insert(
            orderNumber: 'PO-S3',
            supplierId: supplierId,
            warehouseId: w.warehouseId,
            orderDate: DateTime(2026, 1, 1),
          ),
        );
    await w.db.into(w.db.purchaseOrderItems).insert(
          PurchaseOrderItemsCompanion.insert(
            orderId: orderId,
            productId: productId,
            quantity: 2,
            unitCost: 7,
            total: 14,
          ),
        );
    await w.db.into(w.db.productBatches).insert(ProductBatchesCompanion.insert(
          productId: productId,
          warehouseId: w.warehouseId,
          batchNumber: 'B1',
          expiryDate: DateTime(2030, 1, 1),
          unitCost: const Value(7),
        ));

    await w.db.customStatement(
        "INSERT INTO employees (name, salary, salary_type) "
        "VALUES ('موظف', 450, 'daily')");
    await w.db.customStatement(
        "INSERT INTO hr_salary_components (name, amount) VALUES ('بدل', 150)");

    final roleId = await w.db.into(w.db.roles).insert(RolesCompanion.insert(
        name: 'رواتب', isSystemRole: const Value(false)));
    final perm = await (w.db.select(w.db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.hrPayrollView)))
        .getSingle();
    await w.db.addPermissionToRole(roleId, perm.id);
    payrollUser = await w.db.createUser(
        username: 'payroll_viewer',
        password: 'payroll-pw-1',
        displayName: 'Payroll',
        roleId: roleId);

    final branch = (await w.db.select(w.db.branches).get()).first;
    for (final u in [w.userId, payrollUser]) {
      await w.db.into(w.db.userBranchAccess).insert(
          UserBranchAccessCompanion.insert(userId: u, branchId: branch.id));
    }
    await w.grant(PermissionCodes.stockView);
    // A branch-scoped caller reads movements of its branch's warehouses only.
    await (w.db.update(w.db.warehouses)
          ..where((x) => x.id.equals(w.warehouseId)))
        .write(WarehousesCompanion(branchId: Value(branch.id)));
    router = ApiHandler(w.db).buildRouter().call;
  });

  tearDown(() => w.dispose());

  Future<Map<String, dynamic>> get(String path,
      {int? user, String? kind}) async {
    final r = await router(shelf.Request(
      'GET',
      Uri.parse('http://localhost$path'),
      context: {
        ApiUserCtx.userIdKey: ?user,
        'lanDeviceKind': ?kind,
      },
    ));
    final text = await r.readAsString();
    expect(r.statusCode, 200, reason: '$path -> ${r.statusCode} $text');
    return jsonDecode(text) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> pull(String table, _Caller c) =>
      get('/api/sync/pull?table=$table', user: c.user, kind: c.kind);

  List<Map<String, dynamic>> rowsOf(Object? v) =>
      (v as List).cast<Map<String, dynamic>>();

  List<_Caller> entitled() => [
        (label: 'client admin', user: _admin, kind: 'client'),
        (label: 'client cashier', user: w.userId, kind: 'client'),
        (label: 'unkinded pairing', user: w.userId, kind: null),
      ];

  const denied = <_Caller>[
    (label: 'mirror', user: _admin, kind: 'mirror'),
    (label: 'cashier phone', user: _admin, kind: 'pos'),
    (label: 'admin phone', user: _admin, kind: 'admin'),
  ];

  const defaulted = <String, String>{
    'products': 'cost_price',
    'product_units': 'cost_price',
    'sales_invoice_items': 'cost_price',
    'stock_movements': 'unit_cost',
  };

  for (final e in defaulted.entries) {
    group('sync/pull ${e.key}.${e.value}', () {
      test('a signed-in client receives it', () async {
        for (final c in entitled()) {
          final rows = rowsOf((await pull(e.key, c))['rows']);
          expect(rows, isNotEmpty, reason: c.label);
          for (final row in rows) {
            expect(row[e.value], isNotNull, reason: c.label);
          }
        }
      });

      test('a mirror or a phone does not', () async {
        for (final c in denied) {
          final body = await pull(e.key, c);
          final rows = rowsOf(body['rows']);
          expect(rows, isNotEmpty, reason: c.label);
          for (final row in rows) {
            expect(row.containsKey(e.value), isFalse, reason: c.label);
          }
          expect(body['serverTime'], isNotNull, reason: c.label);
        }
      });
    });
  }

  test('sync/pull without a session: no cost and the watermark is held',
      () async {
    for (final table in ['products', 'product_units']) {
      final body = await pull(table, (label: '-', user: null, kind: 'client'));
      final rows = rowsOf(body['rows']);
      expect(rows, isNotEmpty, reason: table);
      for (final row in rows) {
        expect(row.containsKey('cost_price'), isFalse, reason: table);
      }
      expect(body['serverTime'], isNull, reason: table);
    }
  });

  test('sync/pull purchase lines: a mirror gets zeros, a client the figures',
      () async {
    for (final table in ['purchase_invoice_items', 'purchase_order_items']) {
      final client = rowsOf((await pull(
          table, (label: '-', user: _admin, kind: 'client')))['rows']);
      expect(client.single['unit_cost'], 7, reason: table);
      expect(client.single['total'], 14, reason: table);
      for (final c in denied) {
        final row = rowsOf((await pull(table, c))['rows']).single;
        expect(row['unit_cost'], 0, reason: '$table ${c.label}');
        expect(row['total'], 0, reason: '$table ${c.label}');
      }
    }
  });

  test('sync/pull employees.salary needs an HR code', () async {
    for (final kind in ['client', 'mirror']) {
      final body = await pull(
          'employees', (label: '-', user: w.userId, kind: kind));
      final rows = rowsOf(body['rows']);
      expect(rows, isNotEmpty);
      for (final row in rows) {
        expect(row.containsKey('salary'), isFalse, reason: kind);
        expect(row.containsKey('salary_type'), isFalse, reason: kind);
      }
      expect(body['serverTime'], isNull, reason: kind);
    }
    for (final user in [_admin, payrollUser]) {
      final body = await pull(
          'employees', (label: '-', user: user, kind: 'client'));
      final row = rowsOf(body['rows'])
          .singleWhere((r) => r['name'] == 'موظف');
      expect(row['salary'], 450);
      expect(row['salary_type'], 'daily');
      expect(body['serverTime'], isNotNull);
    }
  });

  test('sync/pull payroll amounts are withheld without an HR code', () async {
    final denied = await pull('hr_salary_components',
        (label: '-', user: w.userId, kind: 'client'));
    expect(denied['rows'], isEmpty);
    expect(denied['serverTime'], isNull);
    final allowed = await pull('hr_salary_components',
        (label: '-', user: payrollUser, kind: 'client'));
    expect(rowsOf(allowed['rows']).single['amount'], 150);
  });

  group('REST reads', () {
    const routes = <(String, String, String?, String)>[
      ('/api/product-batches', 'product_batches', null, 'unitCost'),
      ('/api/purchases', 'purchases', 'items', 'unitCost'),
      ('/api/purchase-orders', 'purchase_orders', 'items', 'unitCost'),
      ('/api/stock-movements', 'stock_movements', null, 'unitCost'),
      ('/api/inventory-balances', 'inventory_balances', null, 'averageCost'),
      ('/api/products', 'products', null, 'costPrice'),
      ('/api/product-units', 'product_units', null, 'costPrice'),
    ];

    for (final (path, listKey, childKey, field) in routes) {
      test('$path $field: client yes, mirror and phone no', () async {
        Future<List<Map<String, dynamic>>> read(String kind) async {
          final body = await get(path, user: _admin, kind: kind);
          final list = rowsOf(body[listKey] ?? body.values.first);
          return childKey == null
              ? list
              : [for (final row in list) ...rowsOf(row[childKey])];
        }

        final client = await read('client');
        expect(client, isNotEmpty);
        expect(client.first[field], isNotNull);
        for (final kind in ['mirror', 'pos', 'admin']) {
          final rows = await read(kind);
          expect(rows, isNotEmpty, reason: kind);
          for (final row in rows) {
            expect(row.containsKey(field), isFalse, reason: kind);
          }
        }
      });
    }

    test('/api/sale-bom-consumptions unitCostAtSale', () async {
      // The route serves the row as stored; its BOM parent is irrelevant here.
      await w.db.customStatement('PRAGMA foreign_keys = OFF');
      await w.db.into(w.db.saleBomConsumptions).insert(
            SaleBomConsumptionsCompanion.insert(
              saleInvoiceId: 1,
              saleInvoiceItemId: 1,
              bomId: 1,
              rawMaterialId: productId,
              consumedQty: 1,
              unitCostAtSale: 7,
              warehouseId: w.warehouseId,
              globalId: 's3-bom-1',
            ),
          );
      Future<Map<String, dynamic>> read(String kind) async {
        final body = await get('/api/sale-bom-consumptions',
            user: _admin, kind: kind);
        return rowsOf(body.values.whereType<List>().first).single;
      }

      expect((await read('client'))['unitCostAtSale'], 7);
      expect((await read('mirror')).containsKey('unitCostAtSale'), isFalse);
    });

    test('/api/settings: installation secrets never, screen passwords only '
        'with a session', () async {
      for (final e in {
        'license_key': 'LIC-SECRET',
        'cloud_link_secret': 'CLOUD-SECRET',
        'remote_backup_password': 'BACKUP-SECRET',
        'inventory_access_password': 'GATE-SECRET',
      }.entries) {
        await w.db.setSetting(e.key, e.value);
      }
      final anonymous = jsonEncode(await get('/api/settings'));
      expect(anonymous, isNot(contains('SECRET')));
      final signedIn =
          (await get('/api/settings', user: w.userId))['settings'] as Map;
      expect(signedIn['inventory_access_password'], 'GATE-SECRET');
      for (final key in [
        'license_key',
        'cloud_link_secret',
        'remote_backup_password',
      ]) {
        expect(signedIn.containsKey(key), isFalse, reason: key);
      }
    });
  });

  group('a client keeps what it holds', () {
    late AppDatabase client;

    setUp(() {
      client = AppDatabase.forTesting();
      DeltaPullService.instance.initialize(client);
    });

    tearDown(() async {
      DeltaPullService.instance.initialize(w.db);
      await client.close();
    });

    Future<num?> cell(String sql) async =>
        (await client.customSelect(sql).getSingle()).data.values.first as num?;

    Future<void> apply(String table, _Caller c, bool Function(Map) pick) async {
      final rows = rowsOf((await pull(table, c))['rows']).where(pick);
      for (final row in rows) {
        await DeltaPullService.instance.upsertRowForTest(table, row);
      }
    }

    test('delta rows without cost or salary leave the local values', () async {
      const full = (label: '-', user: _admin, kind: 'client');
      for (final (table, kind, column, value, pick) in [
        (
          'products',
          'mirror',
          'cost_price',
          9,
          (Map r) => r['code'] == 'S3-1',
        ),
        (
          'employees',
          'client',
          'salary',
          900,
          (Map r) => r['name'] == 'موظف',
        ),
      ]) {
        await apply(table, full, pick);
        // A local value the redacted row must not touch.
        await client.customStatement('UPDATE $table SET $column = $value');
        await apply(table, (label: '-', user: w.userId, kind: kind), pick);
      }
      expect(await cell("SELECT cost_price FROM products WHERE code = 'S3-1'"),
          9);
      expect(await cell("SELECT salary FROM employees WHERE name = 'موظف'"),
          900);
    });

    test('REST strategies keep cost when the key is absent', () async {
      await client.customStatement('PRAGMA foreign_keys = OFF');
      await client.into(client.inventoryBalances).insert(
            InventoryBalancesCompanion.insert(
              productId: 1,
              warehouseId: 1,
              averageCost: const Value(9),
            ),
          );
      await InventoryBalanceSyncStrategy(client).syncFromJson({
        'inventory_balances': [
          {'productId': 1, 'warehouseId': 1, 'quantity': 3},
        ],
      });
      expect(await cell('SELECT average_cost FROM inventory_balances'), 9);
      expect(await cell('SELECT quantity FROM inventory_balances'), 3,
          reason: 'the row was applied');

      await client.into(client.productBatches).insert(
            ProductBatchesCompanion.insert(
              id: const Value(5),
              productId: 1,
              warehouseId: 1,
              batchNumber: 'B1',
              expiryDate: DateTime(2030, 1, 1),
              unitCost: const Value(9),
            ),
          );
      await ProductBatchSyncStrategy(client).syncFromJson({
        'product_batches': [
          {
            'id': 5,
            'productId': 1,
            'warehouseId': 1,
            'batchNumber': 'B1',
            'quantity': 2,
          },
        ],
      });
      expect(await cell('SELECT unit_cost FROM product_batches'), 9);
      expect(await cell('SELECT quantity FROM product_batches'), 2,
          reason: 'the row was applied');
    });

    test('a purchase order refreshed without cost keeps its line cost',
        () async {
      Future<Map<String, dynamic>> feed(String kind) =>
          get('/api/purchase-orders', user: _admin, kind: kind);
      await client.customStatement('PRAGMA foreign_keys = OFF');
      final strategy = PurchaseOrderSyncStrategy(client);
      await strategy.syncFromJson(await feed('client'));
      expect(await cell('SELECT unit_cost FROM purchase_order_items'), 7);
      await strategy.syncFromJson(await feed('mirror'));
      expect(await cell('SELECT unit_cost FROM purchase_order_items'), 7);
      expect(await cell('SELECT total FROM purchase_order_items'), 14);
    });

    test('a tokenless bootstrap does not seed the cost tables', () async {
      await DeltaPullService.instance.seedWatermarks(1000);
      for (final table in ['products', 'product_units']) {
        expect(await client.getSettingValue('_watermark__$table') ?? '', '',
            reason: table);
      }
      expect(await client.getSettingValue('_watermark__categories'), '1000');
    });
  });

  test('أ9: cost history stays off a mirror or phone cashier; entries travel',
      () async {
    for (final (key, was, now) in [
      ('cost_price', '3.0000', '3.2000'),
      ('salePrice', '20.000', '21.000'),
    ]) {
      await w.db.logFieldChange(
          entityType: 'product',
          entityId: productId,
          fieldName: key,
          fieldKey: key,
          oldValue: was,
          newValue: now,
          changedBy: _admin,
          changedByName: 'admin',
          transactionId: 'a9');
    }
    Future<Set<Object?>> keys(_Caller c) async => {
          for (final row in rowsOf((await pull('field_audit_logs', c))['rows']))
            row['field_key'],
        };
    for (final kind in ['mirror', 'pos']) {
      final c = (label: kind, user: w.userId, kind: kind);
      expect(await keys(c), contains('salePrice'), reason: kind);
      expect(await keys(c), isNot(contains('cost_price')), reason: kind);
      final entries = await pull('journal_entries', c);
      expect(rowsOf(entries['rows']), isNotEmpty, reason: kind);
    }
    expect(await keys((label: '-', user: w.userId, kind: 'client')),
        contains('cost_price'));
  });

  group('policy guards', () {
    test('an omitted column is nullable or defaulted on the receiver', () async {
      final omitted = {
        ...ConfidentialReadPolicy.omittedCostColumns,
        'employees': ConfidentialReadPolicy.salaryColumns,
      };
      for (final e in omitted.entries) {
        final columns = await w.db
            .customSelect("SELECT * FROM pragma_table_info('${e.key}')")
            .get();
        for (final c in columns) {
          if (!e.value.contains(c.data['name'])) continue;
          expect(c.data['notnull'] == 0 || c.data['dflt_value'] != null, isTrue,
              reason: '${e.key}.${c.data['name']} would fail a client insert');
        }
      }
    });

    test('every pulled cost or salary column is covered by the policy',
        () async {
      final uncovered = <String>[];
      for (final table in DeltaPullService.pullTables) {
        if (ConfidentialReadPolicy.costDocumentTables.contains(table) ||
            ConfidentialReadPolicy.payrollTables.containsKey(table)) {
          continue;
        }
        final covered = {
          ...?ConfidentialReadPolicy.omittedCostColumns[table],
          ...?ConfidentialReadPolicy.zeroedCostColumns[table],
          if (table == 'employees') ...ConfidentialReadPolicy.salaryColumns,
        };
        final columns = await w.db
            .customSelect("SELECT * FROM pragma_table_info('$table')")
            .get();
        for (final c in columns) {
          final name = c.data['name'] as String;
          if (!RegExp('cost|salary').hasMatch(name)) continue;
          if (name == 'cost_center_id' || name == 'cost_type') continue;
          if (!covered.contains(name)) uncovered.add('$table.$name');
        }
      }
      expect(uncovered, isEmpty);
    });

    test('the barcode fallbacks never write 0 for a withheld cost', () {
      for (final path in [
        'lib/presentation/pos/providers/pos_search_controller.dart',
        'lib/presentation/pos_picpos/providers/'
            'picpos_search_controller_barcode.dart',
      ]) {
        expect(File(path).readAsStringSync(),
            isNot(contains("pd['costPrice'] as num? ?? 0")),
            reason: path);
      }
    });
  });
}
