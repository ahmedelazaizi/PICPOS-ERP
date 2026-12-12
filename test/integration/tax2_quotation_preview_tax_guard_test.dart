// S-TAX-2 · ت-1 / ت-2 — the sale-line tax guard also judges
//   * the M1 phone POS PREVIEW (`dryRun`), so the refusal and the correct rate
//     (`lines[].expectedRates`) reach the cashier before the payment dialog;
//   * a quotation line that states a ZERO rate on a taxable item.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/m1_pos_preview_policy.dart';
import 'package:picpos_erp/services/audit_log.dart';

void main() {
  late AppDatabase db;
  late ApiDataHandler data;
  late int roleId;
  late int userId;
  late int taxedDefault; // own rate 0 → company default 14
  late int taxedOwn; // own rate 5
  late int warehouseId;
  var seq = 0;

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
    db = AppDatabase.forTesting();
    AuditLog.configure(ActivityLogger(db));
    await db.setSetting('pos_default_tax_rate', '0.14');
    roleId = await db.into(db.roles).insert(
        RolesCompanion.insert(name: 'qt', isSystemRole: const Value(false)));
    userId = await db.createUser(
        username: 'tax2_q', password: 'pw123456', displayName: 'Q', roleId: roleId);
    await grant(PermissionCodes.salesCreate);
    await grant(PermissionCodes.salesEdit);
    warehouseId = (await db.getDefaultWarehouse())!.id;
    taxedDefault = await db.insertProduct(ProductsCompanion.insert(
        code: 'Q-D', name: 'Q-D', salePrice: const Value(100)));
    taxedOwn = await db.insertProduct(ProductsCompanion.insert(
        code: 'Q-O', name: 'Q-O', salePrice: const Value(100), taxRate: const Value(5)));
    data = ApiDataHandler(db, {});
  });

  tearDown(() async => db.close());

  Request req(String method, String path, Map<String, dynamic> body) =>
      Request(method, Uri.parse('http://localhost$path'),
          body: jsonEncode(body),
          headers: {'content-type': 'application/json'},
          context: {ApiUserCtx.userIdKey: userId});

  Future<(int, Map<String, dynamic>)> run(Future<Response> r) async {
    final res = await r;
    final text = await res.readAsString();
    return (res.statusCode, jsonDecode(text) as Map<String, dynamic>);
  }

  group('quotation', () {
    Map<String, dynamic> quote(Map<String, dynamic> line) => {
          'globalId': 'tax2-q-${++seq}',
          'warehouseId': warehouseId,
          'userId': userId,
          'items': [line],
        };
    Future<int> quotes() async => (await db.select(db.quotations).get()).length;

    test('a ZERO rate on a taxable item is refused with the right rate',
        () async {
      final (s, b) = await run(data.postQuotation(req('POST', '/api/quotations',
          quote({'productId': taxedDefault, 'quantity': 1.0, 'unitPrice': 100.0, 'taxRate': 0.0}))));
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
      final l = (b['lines'] as List).single as Map<String, dynamic>;
      expect(l['productId'], taxedDefault);
      expect((l['expectedRates'] as List).single, closeTo(14, 0.001));
      expect(l['reason'], 'zero_rate_on_taxable_item');
      expect(await quotes(), 0);
    });

    test('the effective rate, or no rate at all, is accepted', () async {
      final (s1, b1) = await run(data.postQuotation(req('POST', '/api/quotations',
          quote({'productId': taxedOwn, 'quantity': 1.0, 'unitPrice': 100.0, 'taxRate': 5.0}))));
      expect(s1, 200, reason: '$b1');
      final (s2, b2) = await run(data.postQuotation(req('POST', '/api/quotations',
          quote({'productId': taxedDefault, 'quantity': 1.0, 'unitPrice': 100.0}))));
      expect(s2, 200, reason: '$b2');
    });

    test('unconditional pos_tax_toggle may state the zero rate', () async {
      await grant(PermissionCodes.posTaxToggle);
      final (s, b) = await run(data.postQuotation(req('POST', '/api/quotations',
          quote({'productId': taxedDefault, 'quantity': 1.0, 'unitPrice': 100.0, 'taxRate': 0.0}))));
      expect(s, 200, reason: '$b');
    });

    test('PUT is guarded the same way', () async {
      final (s1, b1) = await run(data.postQuotation(req('POST', '/api/quotations',
          quote({'productId': taxedOwn, 'quantity': 1.0, 'unitPrice': 100.0, 'taxRate': 5.0}))));
      expect(s1, 200, reason: '$b1');
      final id = (await db.select(db.quotations).get()).single.id;
      final (s, b) = await run(data.putQuotation(
          req('PUT', '/api/quotations/$id', {
            'items': [
              {'productId': taxedDefault, 'quantity': 1.0, 'unitPrice': 100.0, 'taxRate': 0.0}
            ]
          }),
          '$id'));
      expect(s, 403, reason: '$b');
      expect(b['code'], 'tax_override_not_allowed');
    });
  });

  group('M1 preview policy', () {
    SalesInvoiceItemsCompanion line(int pid, double rate) =>
        SalesInvoiceItemsCompanion(
          productId: Value(pid),
          quantity: const Value(1),
          unitPrice: const Value(100),
          total: const Value(100),
          discount: const Value(0),
          taxRate: Value(rate),
          quantityInBase: const Value(1),
        );

    Future<Response?> preview(List<SalesInvoiceItemsCompanion> items) =>
        enforceM1PreviewPolicy(
            req('POST', '/api/m1/pos/sales', {}), db, {'saleType': 'default'}, 0, items);

    test('a stale rate is refused at the preview with the expected rate',
        () async {
      final r = await preview([line(taxedDefault, 0)]);
      expect(r, isNotNull);
      expect(r!.statusCode, 403);
      final b = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
      expect(b['code'], 'tax_override_not_allowed');
      final l = (b['lines'] as List).single as Map<String, dynamic>;
      expect(l['sentRate'], 0);
      expect((l['expectedRates'] as List).single, closeTo(14, 0.001));
    });

    test('the right rates pass the preview', () async {
      expect(await preview([line(taxedDefault, 14), line(taxedOwn, 5)]), isNull);
    });

    test('the route delegates the preview to the combined policy', () {
      final src = File('lib/services/api/routes/api_routes_m1_pos.dart')
          .readAsStringSync();
      expect(src, contains('enforceM1PreviewPolicy('));
    });
  });
}
