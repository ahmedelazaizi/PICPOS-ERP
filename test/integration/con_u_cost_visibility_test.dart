// CON-U (1): cost price must not leave the API for a caller without
// `products_cost_view` (company decision: cost is hidden from whoever lacks it,
// the cashier above all). Every GET that returned `costPrice` is covered:
// products, products/updated, products/barcode, product-units, sales items.
// A holder of the code and the system administrator (role bypass) still see it;
// a request with no verified identity sees none. The handler runs against
// in-memory SQLite exactly like the other `test/integration/api_*` tests.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/sync/strategies/product_sync_strategy.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late shelf.Handler router;
  late int viewerId;
  const adminId = 1;

  setUp(() async {
    w = await ScenarioWorld.create();
    final productId = await w.addProduct('CU-1', price: 20, cost: 7, stock: 50);
    await (w.db.update(w.db.products)..where((p) => p.id.equals(productId)))
        .write(const ProductsCompanion(barcode: Value('6280000000017')));
    await w.db.into(w.db.productUnits).insert(ProductUnitsCompanion.insert(
          productId: productId,
          unitName: 'كرتون',
          costPrice: const Value(70),
        ));
    await w.sell([w.line(productId, 1, 20)]);

    final roleId = await w.db.into(w.db.roles).insert(RolesCompanion.insert(
        name: 'مشاهد تكلفة', isSystemRole: const Value(false)));
    final perm = await (w.db.select(w.db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.productsCostView)))
        .getSingle();
    await w.db.addPermissionToRole(roleId, perm.id);
    viewerId = await w.db.createUser(
        username: 'cost_viewer',
        password: 'viewer-pw-1',
        displayName: 'Cost Viewer',
        roleId: roleId);
    // Non-privileged callers need a branch assignment to read branch-scoped
    // rows (unassigned ones fail closed to zero rows): give both the default one.
    final branch = (await w.db.select(w.db.branches).get()).first;
    for (final u in [w.userId, viewerId]) {
      await w.db.into(w.db.userBranchAccess).insert(
          UserBranchAccessCompanion.insert(userId: u, branchId: branch.id));
    }
    router = ApiHandler(w.db).buildRouter().call;
  });

  tearDown(() => w.dispose());

  Future<Map<String, dynamic>> get(String path, {int? user}) async {
    final r = await router(shelf.Request(
      'GET',
      Uri.parse('http://localhost$path'),
      context: user == null ? const {} : {ApiUserCtx.userIdKey: user},
    ));
    expect(r.statusCode, 200, reason: '$path -> ${r.statusCode}');
    return jsonDecode(await r.readAsString()) as Map<String, dynamic>;
  }

  /// Every cost-bearing row each endpoint returns, as maps.
  Future<Map<String, List<Map<String, dynamic>>>> rowsFor(int? user) async {
    List<Map<String, dynamic>> list(Object? v) =>
        (v as List).cast<Map<String, dynamic>>();
    final products = await get('/api/products', user: user);
    final updated = await get('/api/products/updated?since=2000-01-01T00:00:00',
        user: user);
    final barcode =
        await get('/api/products/barcode?barcode=6280000000017', user: user);
    final units = await get('/api/product-units', user: user);
    final sales = await get('/api/sales', user: user);
    return {
      'products': list(products['products']),
      'products/updated': list(updated['products']),
      'products/barcode': [(barcode['product'] as Map).cast<String, dynamic>()],
      'product-units': list(units['product_units']),
      'sales items': [
        for (final inv in list(sales['sales']).isNotEmpty
            ? list(sales['sales'])
            : list(sales['invoices'] ?? const []))
          ...list(inv['items'])
      ],
    };
  }

  test('user without products_cost_view sees no costPrice anywhere', () async {
    final all = await rowsFor(w.userId);
    for (final e in all.entries) {
      expect(e.value, isNotEmpty, reason: '${e.key} returned no rows');
      for (final row in e.value) {
        expect(row.containsKey('costPrice'), isFalse,
            reason: '${e.key} leaked costPrice to a caller without the code');
      }
    }
  });

  test('request without a verified identity sees no costPrice', () async {
    final all = await rowsFor(null);
    for (final e in all.entries) {
      for (final row in e.value) {
        expect(row.containsKey('costPrice'), isFalse, reason: e.key);
      }
    }
  });

  test('holder of products_cost_view sees costPrice everywhere', () async {
    final all = await rowsFor(viewerId);
    for (final e in all.entries) {
      expect(e.value, isNotEmpty, reason: '${e.key} returned no rows');
      for (final row in e.value) {
        expect(row['costPrice'], isNotNull, reason: e.key);
      }
    }
    expect(all['products']!.single['costPrice'], 7);
    expect(all['product-units']!.single['costPrice'], 70);
  });

  test('system administrator (role bypass) sees costPrice everywhere',
      () async {
    final all = await rowsFor(adminId);
    for (final e in all.entries) {
      for (final row in e.value) {
        expect(row.containsKey('costPrice'), isTrue, reason: e.key);
      }
    }
  });

  test('sync client keeps its local cost when the server omits the key',
      () async {
    final withCost = await get('/api/products', user: adminId);
    final client = AppDatabase.forTesting();
    addTearDown(client.close);
    await ProductSyncStrategy(client).syncFromJson(withCost);
    final local = await (client.select(client.products)
          ..where((p) => p.code.equals('CU-1')))
        .getSingle();
    expect(local.costPrice, 7);

    final hidden = await get('/api/products', user: w.userId);
    await ProductSyncStrategy(client).syncFromJson(hidden);
    final after = await (client.select(client.products)
          ..where((p) => p.code.equals('CU-1')))
        .getSingle();
    expect(after.costPrice, 7,
        reason: 'an omitted cost must not overwrite the local value with 0');
  });
}
