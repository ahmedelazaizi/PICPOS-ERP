/// أسبقية توقيت العميل وحدود التثبيت في POST /api/sales (CLOCK-SKEW).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';
import 'package:picpos_erp/services/clock/clock_skew.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';

void main() {
  late AppDatabase db;
  late ApiSalesHandler api;
  late int userId;
  late int productId;
  late int warehouseId;
  var seq = 0;

  setUp(() async {
    seq = 0;
    StockShortagePolicyService.resetCacheForTest();
    db = AppDatabase.forTesting();
    await db.setSetting('pos_default_tax_rate', '0'); // S-TAX: zero-tax fixture (not a tax test)
    AuditLog.configure(ActivityLogger(db));
    await db.syncDefaultAccounts();
    final roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'clock-cashier', isSystemRole: const Value(false)));
    userId = await db.createUser(
        username: 'clock-u', password: 'pw123456', displayName: 'Clock', roleId: roleId);
    final p = await (db.select(db.permissions)
          ..where((x) => x.code.equals(PermissionCodes.salesCreate)))
        .getSingle();
    await db.into(db.rolePermissions)
        .insert(RolePermissionsCompanion.insert(roleId: roleId, permissionId: p.id));
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'CLK-P', name: 'Clock product',
      salePrice: const Value(10), costPrice: const Value(5),
      trackInventory: const Value(true), allowNegativeSale: const Value(true),
    ));
    await db.adjustStock(
        productId: productId, warehouseId: warehouseId,
        quantity: 100, type: 'opening_stock', unitCost: 5);
    api = ApiSalesHandler(db, {});
  });

  tearDown(() async {
    StockShortagePolicyService.resetCacheForTest();
    await db.close();
  });

  /// يرسل بيعاً بـ[invoiceDate] وترويسات [extra]؛ يعيد تاريخ الفاتورة المخزَّن.
  Future<DateTime> post(Object? invoiceDate,
      {Map<String, String> extra = const {}, bool withIdem = false}) async {
    final n = ++seq;
    final res = await api.postSale(Request('POST', Uri.parse('http://localhost/api/sales'),
        body: jsonEncode({
          'invoiceNumber': 'CLK-$n', 'globalId': 'clk-gid-$n',
          'subtotal': 10, 'discount': 0, 'tax': 0, 'total': 10, 'paid': 10,
          'paymentMethod': 'cash',
          'warehouseId': warehouseId, 'userId': userId,
          'invoiceDate': ?invoiceDate,
          'items': [
            {'productId': productId, 'quantity': 1, 'unitPrice': 10,
             'discount': 0, 'total': 10, 'costPrice': 5}
          ],
        }),
        headers: {
          'content-type': 'application/json',
          if (withIdem) 'X-Idempotency-Key': 'idem-$n',
          ...extra,
        },
        context: {ApiUserCtx.userIdKey: userId}));
    expect(res.statusCode, 200, reason: await res.readAsString());
    final inv = await (db.select(db.salesInvoices)
          ..where((i) => i.globalId.equals('clk-gid-$n')))
        .getSingle();
    return inv.invoiceDate;
  }

  test('نص بلا إزاحة + ترويسة إزاحة العميل (+03:00) ⇒ اللحظة الصحيحة لا لحظة منطقة السيرفر', () async {
    final clientNow = DateTime.now();
    final wallAmman = clientNow.toUtc().add(const Duration(hours: 3));
    final naive = wallAmman.toIso8601String().replaceAll('Z', '');
    final stored = await post(naive, extra: {
      kClockOffsetHeader: '180',
      kClockTimeHeader: isoWithOffset(clientNow),
    });
    expect(stored.toUtc().difference(clientNow.toUtc()).inSeconds.abs(), lessThan(2));
  });

  test('نص بإزاحة صريحة يُحفظ كما هو (لحظة العميل لا الآن)', () async {
    final at = DateTime.now().toUtc().subtract(const Duration(hours: 2));
    final stored = await post(at.toIso8601String());
    expect(stored.toUtc().difference(at).inSeconds.abs(), lessThan(2));
  });

  test('بدون تاريخ ⇒ ساعة السيرفر', () async {
    final stored = await post(null);
    expect(DateTime.now().difference(stored).inSeconds.abs(), lessThan(5));
  });

  test('أكثر من 10 دقائق في المستقبل ⇒ يُثبَّت على ساعة السيرفر', () async {
    final future = DateTime.now().toUtc().add(const Duration(hours: 3));
    final stored = await post(future.toIso8601String());
    expect(DateTime.now().difference(stored).inSeconds.abs(), lessThan(5));
  });

  test('أقدم من 7 أيام بلا طابور ⇒ يُثبَّت؛ وبمفتاح idempotency (طابور) ⇒ يُحفظ الأصلي', () async {
    final old = DateTime.now().toUtc().subtract(const Duration(days: 20));
    final clamped = await post(old.toIso8601String());
    expect(DateTime.now().difference(clamped).inSeconds.abs(), lessThan(5));
    final kept = await post(old.toIso8601String(), withIdem: true);
    expect(kept.toUtc().difference(old).inSeconds.abs(), lessThan(2));
  });
}