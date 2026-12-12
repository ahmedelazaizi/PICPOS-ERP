// SEC-3 (ق-10): قراءتا أرصدة المخزون وحركاته على المضيف — صلاحيةٌ منفصلةٌ
// لكلٍّ منهما (`inventory_view` للأرصدة، `stock_view` للحركات) ونطاقُ
// فرعٍ+مستودعٍ معاً. وسياسةُ جداول الويب تفصلهما كذلك.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/web_table_policy.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

void main() {
  late AppDatabase db;
  late ApiHandler handler;
  late int brA, brB, whA1, whA2, whB1, productId;
  var seq = 0;

  Future<int> user(List<String> codes, {List<int> branches = const []}) async {
    final n = ++seq;
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'r$n', isSystemRole: const Value(false)));
    for (final c in codes) {
      final p = await (db.select(db.permissions)..where((x) => x.code.equals(c)))
          .getSingle();
      await db.into(db.rolePermissions).insert(
          RolePermissionsCompanion.insert(roleId: roleId, permissionId: p.id));
    }
    final id = await db.createUser(
        username: 'sec3_user_$n', password: 'Passw0rd!x$n', displayName: 'sec3 user $n', roleId: roleId);
    await db.setUserBranchAccess(id, branches);
    return id;
  }

  Future<shelf.Response> get(String path, {int? userId}) =>
      handler.buildRouter().call(shelf.Request('GET',
          Uri.parse('http://localhost$path'),
          context: userId != null ? {ApiUserCtx.userIdKey: userId} : const {}));

  Future<Set<int>> whs(String path, String key, int userId) async {
    final r = await get(path, userId: userId);
    final raw = await r.readAsString();
    expect(r.statusCode, 200, reason: raw);
    final body = jsonDecode(raw) as Map<String, dynamic>;
    return (body[key] as List).map((e) => (e as Map)['warehouseId'] as int).toSet();
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    handler = ApiHandler(db);
    seq = 0;
    brA = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'A', globalId: const Value('g-br-a')));
    brB = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'B', globalId: const Value('g-br-b')));
    Future<int> wh(String n, int b) => db.into(db.warehouses).insert(
        WarehousesCompanion.insert(
            name: n, branchId: Value(b), globalId: Value('g-wh-$n')));
    whA1 = await wh('A1', brA);
    whA2 = await wh('A2', brA);
    whB1 = await wh('B1', brB);
    productId = await db.into(db.products).insert(ProductsCompanion.insert(
        name: 'p', code: 'P1', globalId: const Value('g-p')));
    for (final w in [whA1, whA2, whB1]) {
      await db.into(db.inventoryBalances).insert(InventoryBalancesCompanion.insert(
          productId: productId, warehouseId: w, quantity: const Value(5)));
      await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
          productId: productId,
          warehouseId: w,
          movementType: 'adjustment',
          quantity: 1,
          balanceAfter: 1));
    }
  });
  tearDown(() => db.close());

  const bal = '/api/inventory-balances';
  const mov = '/api/stock-movements';

  test('بلا صلاحية: الأرصدةُ والحركاتُ مرفوضتان', () async {
    final u = await user([], branches: [brA]);
    expect((await get(bal, userId: u)).statusCode, 403);
    expect((await get(mov, userId: u)).statusCode, 403);
  });

  test('عرضُ الأرصدة لا يمنح الحركات', () async {
    final u = await user([PermissionCodes.inventoryView], branches: [brA]);
    expect((await get(bal, userId: u)).statusCode, 200);
    expect((await get(mov, userId: u)).statusCode, 403);
  });

  test('عرضُ الحركات لا يمنح الأرصدة', () async {
    final u = await user([PermissionCodes.stockView], branches: [brA]);
    expect((await get(mov, userId: u)).statusCode, 200);
    expect((await get(bal, userId: u)).statusCode, 403);
  });

  test('دورٌ مخصَّص مُنح stock_view يرى الحركات، ومن لم يُمنح لا يراها', () async {
    final granted = await user([PermissionCodes.stockView], branches: [brA]);
    final notGranted = await user([PermissionCodes.inventoryView], branches: [brA]);
    expect(await whs(mov, 'stock_movements', granted), {whA1, whA2});
    expect((await get(mov, userId: notGranted)).statusCode, 403);
  });

  test('مستخدمُ فرع ب لا يرى فرع أ (أرصدةً وحركات)', () async {
    final u = await user(
        [PermissionCodes.inventoryView, PermissionCodes.stockView],
        branches: [brB]);
    expect(await whs(bal, 'inventory_balances', u), {whB1});
    expect(await whs(mov, 'stock_movements', u), {whB1});
    // طلبُ فرعٍ أجنبيّ يُقصّ على فرعه.
    expect(await whs('$bal?branch_id=$brA', 'inventory_balances', u), {whB1});
  });

  test('تخصيصُ مستودعٍ واحد داخل الفرع يقصر القراءة عليه', () async {
    final u = await user(
        [PermissionCodes.inventoryView, PermissionCodes.stockView],
        branches: [brA]);
    await db.into(db.userWarehouseAccess).insert(
        UserWarehouseAccessCompanion.insert(userId: u, warehouseId: whA1));
    expect(await whs(bal, 'inventory_balances', u), {whA1});
    expect(await whs(mov, 'stock_movements', u), {whA1});
  });

  test('مستودعاتٌ في فروعٍ مختلفة: القراءةُ تضمّها وتستثني غيرَها', () async {
    final u = await user(
        [PermissionCodes.inventoryView, PermissionCodes.stockView],
        branches: [brA, brB]);
    for (final w in [whA1, whB1]) {
      await db.into(db.userWarehouseAccess).insert(
          UserWarehouseAccessCompanion.insert(userId: u, warehouseId: w));
    }
    expect(await whs(bal, 'inventory_balances', u), {whA1, whB1});
    expect(await whs(mov, 'stock_movements', u), {whA1, whB1});
  });

  test('المدير يرى كلَّ المستودعات', () async {
    expect(await whs(bal, 'inventory_balances', 1), {whA1, whA2, whB1});
    expect(await whs(mov, 'stock_movements', 1), {whA1, whA2, whB1});
  });

  test('سحبُ الحركات عبر sync/pull: رمزُ الحركات والنطاق', () async {
    final balOnly =
        await user([PermissionCodes.inventoryView], branches: [brA]);
    final r = await get('/api/sync/pull?table=stock_movements',
        userId: balOnly);
    expect(r.statusCode, 403);
    final movUser = await user([PermissionCodes.stockView], branches: [brA]);
    await db.into(db.userWarehouseAccess).insert(
        UserWarehouseAccessCompanion.insert(userId: movUser, warehouseId: whA2));
    final ok = await get('/api/sync/pull?table=stock_movements',
        userId: movUser);
    expect(ok.statusCode, 200);
    final rows = (jsonDecode(await ok.readAsString())['rows'] as List)
        .map((e) => (e as Map)['warehouse_id'])
        .toSet();
    expect(rows, {whA2});
  });

  test('سياسةُ جداول الويب تفصل الحركاتِ عن الأرصدة', () {
    final invOnly =
        WebTablePolicy.allowedTables([PermissionCodes.inventoryView]);
    expect(invOnly.contains('inventory_balances'), isTrue);
    expect(invOnly.contains('stock_movements'), isFalse);
    final movOnly = WebTablePolicy.allowedTables([PermissionCodes.stockView]);
    expect(movOnly.contains('stock_movements'), isTrue);
    expect(movOnly.contains('inventory_balances'), isFalse);
  });

  test('تسويةُ المخزون على مستودعٍ خارج نطاق المستخدم تُرفض', () async {
    final u = await user([PermissionCodes.inventoryEdit], branches: [brA]);
    await db.into(db.userWarehouseAccess).insert(
        UserWarehouseAccessCompanion.insert(userId: u, warehouseId: whA1));
    Future<shelf.Response> adjust(int wh) => handler.buildRouter().call(
        shelf.Request('POST', Uri.parse('http://localhost/api/inventory/adjust'),
            body: jsonEncode({
              'productId': productId,
              'warehouseId': wh,
              'quantity': 1,
              'type': 'adjustment',
            }),
            context: {ApiUserCtx.userIdKey: u}));
    final denied = await adjust(whB1);
    expect(denied.statusCode, 403);
    expect(await denied.readAsString(), contains('warehouse_scope'));
    final deniedSibling = await adjust(whA2);
    expect(deniedSibling.statusCode, 403);
  });
}
