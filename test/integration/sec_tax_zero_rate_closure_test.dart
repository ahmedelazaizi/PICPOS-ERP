// S-TAX — closing the zero-rate hole of a taxable (non exempt) item.
//
// A non-exempt item whose own rate is 0 with a company default > 0 used to
// accept a line rate of 0 from a client without `pos_tax_toggle` (the guard
// also accepted "the raw product rate"). Now the ONLY accepted rate is the
// effective one, the rejected zero is audited with its own reason, and a
// signed approval proof stands in for a CONDITIONAL grant only, never for
// "no grant".
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/audit_log.dart';

void main() {
  late AppDatabase db;
  late ApiSalesHandler handler;
  late int roleId;
  late int cashierId;
  late int zeroRateProduct;
  late int warehouseId;
  var seq = 0;
  const admin = 1;

  Future<void> grant(String code, {String? mode}) async {
    final perm = await (db.select(db.permissions)
          ..where((p) => p.code.equals(code)))
        .getSingle();
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(
        roleId: roleId,
        permissionId: perm.id,
        grantMode: mode == null ? const Value.absent() : Value(mode)));
  }

  setUp(() async {
    ApiSessionToken.setKeyForTesting('sec-tax-key');
    ApprovalProofStore.resetForTesting();
    db = AppDatabase.forTesting();
    AuditLog.configure(ActivityLogger(db));
    roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'كاشير', isSystemRole: const Value(false)));
    cashierId = await db.createUser(
        username: 'sec_tax',
        password: 'pw123456',
        displayName: 'SecTax',
        roleId: roleId);
    await grant(PermissionCodes.salesCreate);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    // Taxable (NOT exempt), no own rate, company default 14 %.
    await db.setSetting('pos_default_tax_rate', '0.14');
    zeroRateProduct = await db.insertProduct(ProductsCompanion.insert(
      code: 'Z0',
      name: 'Z0',
      salePrice: const Value(100.0),
      costPrice: const Value(60.0),
      taxRate: const Value(0.0),
      currentStock: const Value(1000),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
      productId: zeroRateProduct,
      warehouseId: warehouseId,
      quantity: 1000,
      type: 'purchase',
      unitCost: 60,
    );
    handler = ApiSalesHandler(db, {});
  });

  tearDown(() async => db.close());

  Future<(int, Map<String, dynamic>)> post(
    double sentRate, {
    Map<String, String> headers = const {},
  }) async {
    final tax = 100 * sentRate / 100;
    final n = ++seq;
    final r = await handler.postSale(Request(
      'POST',
      Uri.parse('http://localhost/api/sales'),
      body: jsonEncode({
        'invoiceNumber': 'ZT-$n',
        'globalId': 'zt-gid-$n',
        'subtotal': 100.0,
        'discount': 0.0,
        'tax': tax,
        'total': 100 + tax,
        'paid': 100 + tax,
        'paymentMethod': 'cash',
        'saleType': 'default',
        'warehouseId': warehouseId,
        'userId': cashierId,
        'items': [
          {
            'productId': zeroRateProduct,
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
      headers: {'Content-Type': 'application/json', ...headers},
      context: {ApiUserCtx.userIdKey: cashierId},
    ));
    final raw = await r.readAsString();
    Map<String, dynamic> j = {};
    try {
      j = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    return (r.statusCode, j);
  }

  Future<int> invoiceCount() async =>
      (await db.select(db.salesInvoices).get()).length;

  Map<String, String> proofHeaders(String idem) => {
        'x-approval-proof': ApprovalProof.mint(
          permission: PermissionCodes.posTaxToggle,
          requesterId: cashierId,
          approverId: admin,
        )!,
        'x-idempotency-key': idem,
      };

  test('zero rate on a taxable zero-rate item is rejected, audited with its '
      'own reason, nothing stored', () async {
    final (status, body) = await post(0);
    expect(status, 403);
    expect(body['code'], 'tax_override_not_allowed');
    expect(await invoiceCount(), 0);

    final logs = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('sale_tax_override_rejected')))
        .get();
    expect(logs, hasLength(1));
    expect(logs.single.newValue ?? '', contains('zero_rate_on_taxable_item'));
  });

  test('the effective rate (14) is accepted', () async {
    final (status, body) = await post(14);
    expect(status, 200, reason: '$body');
    expect(await invoiceCount(), 1);
  });

  test('a presence approval proof does NOT rescue a user with no grant at all',
      () async {
    final (status, body) = await post(0, headers: proofHeaders('k-none'));
    expect(status, 403, reason: '$body');
    expect(body['code'], 'tax_override_not_allowed');
    expect(await invoiceCount(), 0);
    // The proof was not consumed (no `manager_approval_used` row).
    final used = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals(ApprovalProofStore.useAction)))
        .get();
    expect(used, isEmpty);
  });

  test('a CONDITIONAL holder with a valid proof is accepted', () async {
    await grant(PermissionCodes.posTaxToggle,
        mode: PermissionCodes.grantConditional);
    final (status, body) = await post(0, headers: proofHeaders('k-cond'));
    expect(status, 200, reason: '$body');
    expect(await invoiceCount(), 1);
  });

  test('a CONDITIONAL holder without a proof is still approval_required',
      () async {
    await grant(PermissionCodes.posTaxToggle,
        mode: PermissionCodes.grantConditional);
    final (status, body) = await post(0);
    expect(status, 403);
    expect(body['code'], 'approval_required');
    expect(await invoiceCount(), 0);
  });
}
