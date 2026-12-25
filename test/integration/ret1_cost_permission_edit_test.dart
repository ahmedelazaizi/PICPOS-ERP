// RET-1 / R-4: a user who may edit purchases but not their cost saves an invoice
// back as the screen shows it. 3 pieces at 10.000 are stored at 3.333 each and
// shown at 3.333333, which is not a changed cost.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/services/purchase_cost_policy.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/domain/models/purchase_edit_change.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart' show Request;

import '../phase1/edit_no_change/support/edit_world.dart';

void main() {
  late EditWorld w;
  setUp(() async => w = await EditWorld.create(AppDatabase.forTesting()));
  tearDown(() async {
    w.container.dispose();
    await w.db.close();
  });

  Future<void> withdrawCostEdit() async {
    final perm = await (w.db.select(w.db.permissions)
          ..where((p) => p.code.equals(PermissionCodes.purchasesCostEdit)))
        .getSingle();
    await (w.db.delete(w.db.rolePermissions)
          ..where((r) => r.permissionId.equals(perm.id)))
        .go();
    expect(
        await w.db
            .userHasPermission(w.userId, PermissionCodes.purchasesCostEdit),
        isFalse);
  }

  PicPosInvoiceLine line(int product, double qty, double price,
          {double discount = 0, double tax = 0}) =>
      PicPosInvoiceLine(
          productId: product,
          productName: 'p',
          quantity: qty,
          unitPrice: price,
          discount: discount,
          taxRate: tax,
          taxEnabled: tax > 0);

  for (final (name, build, header) in <(
    String,
    List<PicPosInvoiceLine> Function(int a, int b),
    double
  )>[
    ('3 pieces at 10.000', (a, b) => [line(a, 3, 10 / 3)], 0),
    ('a document discount', (a, b) => [line(a, 3, 10 / 3), line(b, 7, 1.5)], 2),
    ('a line discount and tax',
        (a, b) => [line(a, 3, 10 / 3, discount: 1, tax: 16)], 0),
  ]) {
    test('$name: saved back unchanged, or with a note', () async {
      final a = await w.product();
      final b = await w.product();
      final id = await w.buy(build(a, b), headerDiscount: header);
      await withdrawCostEdit();
      final before = await w.books();

      expect(await w.resave(id), PurchaseEditOutcome.unchanged);
      expect(await w.resave(id, notes: 'note'), PurchaseEditOutcome.textOnly);
      expect(await w.books(), before);

      await expectLater(
          w.resave(id,
              editLines: (lines) => [
                    lines.first.copyWith(unitPrice: lines.first.unitPrice + 0.01),
                    ...lines.skip(1),
                  ]),
          throwsA(isA<PurchaseCostEditForbidden>()));
      expect(await w.books(), before);
    });
  }

  test('the host accepts the same save and still refuses a new cost', () async {
    final a = await w.product();
    final id = await w.buy([line(a, 3, 10 / 3)]);
    await withdrawCostEdit();

    Future<int> put(double cost) async {
      final res = await ApiPurchaseHandler(w.db, {}).putPurchase(
          Request('PUT', Uri.parse('http://localhost:8080/api/purchases/$id'),
              context: {ApiUserCtx.userIdKey: w.userId},
              body: json.encode({
                'supplierId': w.supplierId,
                'warehouseId': w.warehouseId,
                'paid': 0,
                'paymentMethod': 'credit',
                'supplierInvoiceNumber': (await w.db.getPurchaseInvoiceById(id))!
                    .supplierInvoiceNumber,
                'items': [
                  {'productId': a, 'quantity': 3, 'unitCost': cost, 'taxRate': 0},
                ],
              })),
          '$id');
      return res.statusCode;
    }

    expect(await put(10 / 3), 200);
    expect(await put(3.333), 200, reason: 'the stored cost');
    expect(await put(3.34), 422);
    expect((await w.db.getPurchaseInvoiceById(id))!.total, 10);
  });
}