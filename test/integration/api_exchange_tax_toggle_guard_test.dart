// The tax-rate guard (server_sale_tax_guard.dart) on the exchange's
// replacement SALE leg. Return legs / direct returns are NOT judged against
// today's product rate: they carry the ORIGINAL invoice line's rate, and since
// S-TAX-2 (server_return_tax_guard.dart) a different rate is refused.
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

void main() {
  late AppDatabase db;
  late ApiSalesHandler handler;
  late int cashierId;
  late int cashierRoleId;
  late int productId;
  late int taxedId;
  late int warehouseId;
  late int originalId;
  var seq = 0;

  Future<void> grant(String code) async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(
        roleId: cashierRoleId, permissionId: perm.id));
  }

  setUp(() async {
    seq = 0;
    db = AppDatabase.forTesting();
    AuditLog.configure(ActivityLogger(db));
    cashierRoleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    cashierId = await db.createUser(
        username: 'xt_cashier',
        password: 'pw123456',
        displayName: 'XT',
        roleId: cashierRoleId);
    await grant(PermissionCodes.salesCreate);
    await grant(PermissionCodes.salesReturnCreate);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    Future<int> product(String code, double rate) async {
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
          unitCost: 60);
      return id;
    }

    productId = await product('XT-P', 0);
    taxedId = await product('XT-T', 16);
    originalId = await db.createSalesInvoice(
      invoiceNumber: 'XT-ORIG',
      warehouseId: warehouseId,
      userId: 1,
      subtotal: 1000,
      discount: 0,
      tax: 0,
      total: 1000,
      paid: 1000,
      paymentMethod: 'cash',
      globalId: 'xt-orig-gid',
      items: [
        SalesInvoiceItemsCompanion(
          productId: Value(productId),
          quantity: const Value(10),
          unitPrice: const Value(100),
          discount: const Value(0),
          total: const Value(1000),
          costPrice: const Value(60),
        ),
      ],
    );
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() async => db.close());

  Request req(String path, Map<String, dynamic> body) => Request(
        'POST',
        Uri.parse('http://localhost/api/sales/$path'),
        body: jsonEncode(body),
        headers: {'Content-Type': 'application/json'},
        context: {ApiUserCtx.userIdKey: cashierId},
      );

  Map<String, dynamic> line(int pid, double rate) {
    final tax = 100 * rate / 100;
    return {
      'productId': pid,
      'quantity': 1.0,
      'unitPrice': 100.0,
      'discount': 0.0,
      'taxRate': rate,
      'taxAmount': tax,
      'total': 100 + tax,
      'costPrice': 60.0,
    };
  }

  Future<Response> exchange({
    required double saleRate,
    double returnRate = 0,
  }) {
    final n = ++seq;
    final tax = 100 * saleRate / 100;
    return handler.postSalesExchange(req('exchange', {
      'exchangeKey': 'xt-ex-$n',
      'originalInvoiceId': originalId,
      'isFullReturn': false,
      'returnLegs': [
        {
          'globalId': 'xt-exr-$n',
          'invoiceNumber': 'XT-XR$n',
          'warehouseId': warehouseId,
          'userId': cashierId,
          'subtotal': 100.0,
          'total': 100.0,
          'paid': 0,
          'items': [line(productId, returnRate)],
        },
      ],
      'sale': {
        'globalId': 'xt-exs-$n',
        'invoiceNumber': 'XT-XS$n',
        'warehouseId': warehouseId,
        'userId': cashierId,
        'subtotal': 100.0,
        'discount': 0.0,
        'tax': tax,
        'total': 100 + tax,
        'paid': 100 + tax,
        'paymentMethod': 'cash',
        'items': [line(taxedId, saleRate)],
      },
    }));
  }

  Future<int> invoiceCount() async =>
      (await db.select(db.salesInvoices).get()).length;

  test('exchange sale leg with the product rate (16) → 200', () async {
    final r = await exchange(saleRate: 16);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect(await invoiceCount(), 3);
  });

  test('exchange sale leg drops the tax (0 for a 16% product) → 403, nothing '
      'written', () async {
    final r = await exchange(saleRate: 0);
    final raw = await r.readAsString();
    expect(r.statusCode, 403, reason: raw);
    final body = jsonDecode(raw) as Map<String, dynamic>;
    expect(body['code'], 'tax_override_not_allowed');
    expect(await invoiceCount(), 1);
  });

  test('exchange sale leg dropping the tax is accepted with pos_tax_toggle',
      () async {
    await grant(PermissionCodes.posTaxToggle);
    final r = await exchange(saleRate: 0);
    expect(r.statusCode, 200, reason: await r.readAsString());
  });

  test('return legs carry the ORIGINAL line rate: 16 on a line sold at 0% is '
      'refused (S-TAX-2); the original rate is accepted', () async {
    final bad = await exchange(saleRate: 16, returnRate: 16);
    final raw = await bad.readAsString();
    expect(bad.statusCode, 403, reason: raw);
    expect((jsonDecode(raw) as Map<String, dynamic>)['code'],
        'tax_override_not_allowed');
    final ok = await exchange(saleRate: 16, returnRate: 0);
    expect(ok.statusCode, 200, reason: await ok.readAsString());
  });

  test('POST /api/sales/return with a rate that differs from the original '
      'line is refused by the return tax guard (S-TAX-2)', () async {
    final r = await handler.postSalesReturn(req('return', {
      'globalId': 'xt-ret-1',
      'invoiceNumber': 'XT-R1',
      'originalInvoiceId': originalId,
      'subtotal': 100.0,
      'discount': 0,
      'tax': 16.0,
      'total': 116.0,
      'paid': 0,
      'paymentMethod': 'cash',
      'warehouseId': warehouseId,
      'userId': cashierId,
      'items': [line(productId, 16)],
    }));
    final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
    expect(r.statusCode, 403);
    expect(body['code'], 'tax_override_not_allowed');
  });
}
