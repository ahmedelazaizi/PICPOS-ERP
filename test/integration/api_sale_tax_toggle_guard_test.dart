// SEC-A — POST /api/sales: a line that drops the product's tax (taxRate 0 /
// taxAmount 0 in the body) by a direct request, for a user WITHOUT
// `pos_tax_toggle`. Probe of the enforcement-map claim (pos_tax_toggle is
// UI-only).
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
  late int warehouseId;
  var seq = 0;

  Future<void> grant(String code) async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(
        roleId: cashierRoleId, permissionId: perm.id));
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
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'TAX-P',
      name: 'Taxed item',
      salePrice: const Value(100.0),
      costPrice: const Value(60.0),
      taxRate: const Value(16.0),
      currentStock: const Value(1000),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: productId,
      warehouseId: warehouseId,
      quantity: 1000,
      type: 'purchase',
      unitCost: 60,
    );
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() async => db.close());

  /// [sentRate] is the `taxRate` placed in the body (the product carries 16).
  Future<Response> post({required int userId, required double sentRate}) {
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
        'saleType': 'default',
        'warehouseId': warehouseId,
        'userId': userId,
        'items': [
          {
            'productId': productId,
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
    ));
  }

  Future<List<dynamic>> invoices() => db.select(db.salesInvoices).get();

  test('baseline: honest 16% line from a sales-only cashier is accepted',
      () async {
    final r = await post(userId: cashierId, sentRate: 16);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect((await invoices()).single.tax, closeTo(16, 0.01));
  });

  // CONFIRMED GAP (observed: HTTP 200, invoice stored with tax 0 / total 100
  // for a 16% product, no pos_tax_toggle). Left skipped: the host has no
  // reference rate other than the client's own `taxRate` (the product rate and
  // `pos_default_tax_rate` are not consulted), and the sales-invoice form's
  // per-line tax override (line_tax_rate_override.dart, an owner-approved
  // exception) has NO permission today — gating reductions on pos_tax_toggle
  // would reject that legitimate flow for sales-only users. Needs an owner
  // decision on which permission guards a line-tax override; see
  // .agents/qa/security_batch_a_report.md.
  test('sales-only cashier sends taxRate 0 for a 16% product → rejected, '
      'nothing stored', () async {
    final r = await post(userId: cashierId, sentRate: 0);
    expect(r.statusCode, 403, reason: await r.readAsString());
    expect(await invoices(), isEmpty);
  },
      skip: 'Confirmed gap: host accepts taxRate 0 without pos_tax_toggle; '
          'fix needs a permission decision for the invoice-form line-tax '
          'override (would break sales-only users otherwise).');

  test('holder of pos_tax_toggle may send taxRate 0', () async {
    await grant(PermissionCodes.posTaxToggle);
    final r = await post(userId: cashierId, sentRate: 0);
    expect(r.statusCode, 200, reason: await r.readAsString());
    expect((await invoices()).single.tax, closeTo(0, 0.001));
  });
}
