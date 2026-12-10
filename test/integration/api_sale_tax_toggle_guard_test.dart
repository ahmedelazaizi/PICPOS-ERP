// POST /api/sales — a line tax rate that differs from the expected one
// (product rate / exempt flag / company default) needs `pos_tax_toggle`
// granted unconditionally; a rate off the allowed ladder is refused even for
// the holder (owner decision (a)+(c)). The guard lives in
// lib/services/api/server_sale_tax_guard.dart.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/audit_log.dart';

/// A response read once (shelf bodies can be read a single time).
class R {
  R(this.statusCode, this.raw);
  final int statusCode;
  final String raw;
  Map<String, dynamic> get json {
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  static Future<R> of(Response r) async => R(r.statusCode, await r.readAsString());
}

void main() {
  late AppDatabase db;
  late ApiSalesHandler handler;
  late int cashierId;
  late int cashierRoleId;
  late int productId;
  late int warehouseId;
  var seq = 0;

  Future<void> grant(String code, {String? mode}) async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(
        roleId: cashierRoleId,
        permissionId: perm.id,
        grantMode: mode == null ? const Value.absent() : Value(mode)));
  }

  Future<int> addProduct(String code, double rate) async {
    final id = await db.insertProduct(ProductsCompanion.insert(
      code: code,
      name: code,
      salePrice: const Value(100.0),
      costPrice: const Value(60.0),
      taxRate: Value(rate),
      currentStock: const Value(1000),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: id,
      warehouseId: warehouseId,
      quantity: 1000,
      type: 'purchase',
      unitCost: 60,
    );
    return id;
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    AuditLog.configure(ActivityLogger(db));
    cashierRoleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    cashierId = await db.createUser(
        username: 'tax_cashier',
        password: 'pw123456',
        displayName: 'TaxCashier',
        roleId: cashierRoleId);
    await grant(PermissionCodes.salesCreate);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    productId = await addProduct('TAX-P', 16.0);
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() async => db.close());

  /// [sentRate] is the `taxRate` placed in the body (the product carries 16
  /// unless [forProduct] is given).
  Future<R> post({
    required int userId,
    required double sentRate,
    int? forProduct,
    String saleType = 'default',
  }) {
    final tax = 100 * sentRate / 100;
    final n = ++seq;
    return handler.postSale(Request(
      'POST',
      Uri.parse('http://localhost/api/sales'),
      body: jsonEncode({
        'invoiceNumber': 'TX-$n',
        'globalId': 'tx-gid-$n',
        'subtotal': 100.0,
        'discount': 0.0,
        'tax': tax,
        'total': 100 + tax,
        'paid': 100 + tax,
        'paymentMethod': 'cash',
        'saleType': saleType,
        'warehouseId': warehouseId,
        'userId': userId,
        'items': [
          {
            'productId': forProduct ?? productId,
            'quantity': 1.0,
            'unitPrice': 100.0,
            'discount': 0.0,
            'taxRate': sentRate,
            'taxAmount': tax,
            'total': 100 + tax,
            'costPrice': 60.0,
          },
        ],
      }),
      headers: {'Content-Type': 'application/json'},
      context: {ApiUserCtx.userIdKey: userId},
    )).then(R.of);
  }

  Future<List<SalesInvoiceData>> invoices() => db.select(db.salesInvoices).get();

  test('baseline: honest 16% line from a sales-only cashier is accepted',
      () async {
    final r = await post(userId: cashierId, sentRate: 16);
    expect(r.statusCode, 200, reason: r.raw);
    expect((await invoices()).single.tax, closeTo(16, 0.01));
  });

  test('sales-only cashier sends taxRate 0 for a 16% product → rejected, '
      'nothing stored', () async {
    final r = await post(userId: cashierId, sentRate: 0);
    expect(r.statusCode, 403, reason: r.raw);
    final b = r.json;
    expect(b['code'], 'tax_override_not_allowed');
    expect(b['error'], contains('الضريبة'));
    expect(await invoices(), isEmpty);
  });

  test('sales-only cashier sends another ladder rate (10) → 403', () async {
    final r = await post(userId: cashierId, sentRate: 10);
    expect(r.statusCode, 403, reason: r.raw);
    expect(r.json['code'], 'tax_override_not_allowed');
    expect(await invoices(), isEmpty);
  });

  test('holder of an unconditional pos_tax_toggle may send taxRate 0',
      () async {
    await grant(PermissionCodes.posTaxToggle);
    final r = await post(userId: cashierId, sentRate: 0);
    expect(r.statusCode, 200, reason: r.raw);
    expect((await invoices()).single.tax, closeTo(0, 0.001));
  });

  test('holder may send another ladder rate (10)', () async {
    await grant(PermissionCodes.posTaxToggle);
    final r = await post(userId: cashierId, sentRate: 10);
    expect(r.statusCode, 200, reason: r.raw);
    expect((await invoices()).single.tax, closeTo(10, 0.001));
  });

  test('holder sending a rate off the ladder (7) → 422, nothing stored',
      () async {
    await grant(PermissionCodes.posTaxToggle);
    final r = await post(userId: cashierId, sentRate: 7);
    expect(r.statusCode, 422, reason: r.raw);
    expect(r.json['code'], 'tax_rate_not_allowed');
    expect(await invoices(), isEmpty);
  });

  test('holder sending a negative rate → 422', () async {
    await grant(PermissionCodes.posTaxToggle);
    final r = await post(userId: cashierId, sentRate: -5);
    expect(r.statusCode, 422, reason: r.raw);
    expect(await invoices(), isEmpty);
  });

  test('conditional pos_tax_toggle (cond:) → 403 approval_required', () async {
    await grant(PermissionCodes.posTaxToggle,
        mode: PermissionCodes.grantConditional);
    final r = await post(userId: cashierId, sentRate: 0);
    expect(r.statusCode, 403, reason: r.raw);
    expect(r.json['code'], 'approval_required');
    expect(await invoices(), isEmpty);
  });

  test('exempt product, rate 0 sent → accepted without any permission',
      () async {
    final exempt = await addProduct('TAX-EX', 0);
    await db.setProductTaxExempt(exempt, true);
    final r = await post(userId: cashierId, sentRate: 0, forProduct: exempt);
    expect(r.statusCode, 200, reason: r.raw);
    expect((await invoices()).single.tax, closeTo(0, 0.001));
  });

  test('exempt product, a taxed rate sent → 403 (differs from 0)', () async {
    final exempt = await addProduct('TAX-EX2', 16);
    await db.setProductTaxExempt(exempt, true);
    final r = await post(userId: cashierId, sentRate: 16, forProduct: exempt);
    expect(r.statusCode, 403, reason: r.raw);
    expect(await invoices(), isEmpty);
  });

  // S-TAX: before, a taxable item with no own rate also accepted 0 (the phone
  // stated the raw product rate). The catalog now carries the effective rate,
  // so the ONLY accepted rate is the company default; 0 needs the grant.
  test('product with no own rate and a 14% default: only 14 is accepted; '
      '0 and anything else need the grant', () async {
    final plain = await addProduct('TAX-NONE', 0);
    await db.setSetting('pos_default_tax_rate', '0.14');
    final zero = await post(userId: cashierId, sentRate: 0, forProduct: plain);
    expect(zero.statusCode, 403, reason: zero.raw);
    expect(zero.json['code'], 'tax_override_not_allowed');
    expect((await post(userId: cashierId, sentRate: 14, forProduct: plain))
            .statusCode,
        200);
    final r = await post(userId: cashierId, sentRate: 5, forProduct: plain);
    expect(r.statusCode, 403, reason: r.raw);
    expect(await invoices(), hasLength(1));
  });

  test('saleType return is outside the check (rate of the original invoice)',
      () async {
    final r = await post(userId: cashierId, sentRate: 0, saleType: 'return');
    expect(r.statusCode, isNot(403), reason: r.raw);
    final b = r.json;
    expect(b['code'], isNot('tax_override_not_allowed'));
  });
}
