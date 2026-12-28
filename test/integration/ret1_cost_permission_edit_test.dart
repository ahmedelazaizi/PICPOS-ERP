// RET-1 / R-4: a user who may edit purchases but not their cost saves an invoice
// back as the screen shows it. 3 pieces at 10.000 are stored at 3.33333… each
// (ACC-1) and shown at 3.333, which is not a changed cost: the save is accepted
// and the stored cost stays exact, so the invoice stays 10.000 and not 9.999.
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

  /// PUT of [id] by [w]'s user, as a client that got `unitCost` from the host.
  Future<({int status, Map<String, dynamic> body})> put(
      int id, List<Map<String, dynamic>> items,
      {Map<String, dynamic> more = const {}}) async {
    final res = await ApiPurchaseHandler(w.db, {}).putPurchase(
        Request('PUT', Uri.parse('http://localhost:8080/api/purchases/$id'),
            context: {ApiUserCtx.userIdKey: w.userId},
            body: json.encode({
              'supplierId': w.supplierId,
              'warehouseId': w.warehouseId,
              'paid': 0,
              'paymentMethod': 'credit',
              'supplierInvoiceNumber':
                  (await w.db.getPurchaseInvoiceById(id))!.supplierInvoiceNumber,
              'items': items,
              ...more,
            })),
        '$id');
    return (
      status: res.statusCode,
      body: json.decode(await res.readAsString()) as Map<String, dynamic>,
    );
  }

  Map<String, dynamic> sent(int product, double qty, double cost,
          {double? total}) =>
      {
        'productId': product,
        'quantity': qty,
        'unitCost': cost,
        'taxRate': 0,
        'total': ?total,
      };

  Future<double> totalOf(int id) async =>
      (await w.db.getPurchaseInvoiceById(id))!.total;

  test('the host accepts the same save and still refuses a new cost', () async {
    final a = await w.product();
    final id = await w.buy([line(a, 3, 10 / 3)]);
    await withdrawCostEdit();
    final before = await w.books();

    for (final cost in [10 / 3, 3.333]) {
      final r = await put(id, [sent(a, 3, cost)]);
      expect(r.status, 200, reason: '$cost');
      expect(r.body['changed'], isFalse, reason: '$cost');
    }
    for (final cost in [3.34, 3.334, 3.332, 3.3334]) {
      expect((await put(id, [sent(a, 3, cost)])).status, 422, reason: '$cost');
    }
    expect(await w.books(), before);
    expect(await totalOf(id), 10);
  });

  test('host: the shown cost with another change posts the exact cost', () async {
    final a = await w.product();
    final id = await w.buy([line(a, 3, 10 / 3)]);
    await withdrawCostEdit();

    expect((await put(id, [sent(a, 6, 3.333)])).status, 200);
    expect(await totalOf(id), 20);
    // Its own totals add up the rounded cost: accepted, not posted.
    expect(
        (await put(id, [sent(a, 9, 3.333, total: 29.997)],
                more: {'total': 29.997}))
            .status,
        200);
    expect(await totalOf(id), 30);
    final item = (await w.db.getPurchaseInvoiceItems(id)).single;
    expect(item.unitCost, closeTo(10 / 3, 1e-9));
    expect((await w.db.getPartyById(w.supplierId))!.balance, 30);
    expect((await w.db.getProductById(a))!.costPrice, closeTo(10 / 3, 1e-9));
    await w.expectSoundLedger();
  });

  test('host: a large quantity is not repriced by the shown cost', () async {
    final a = await w.product();
    final id = await w.buy([line(a, 10000, 0.0124)]);
    await withdrawCostEdit();

    for (final total in [120.0, 124.0]) {
      final r = await put(id, [sent(a, 10000, 0.012, total: total)],
          more: {'total': total});
      expect(r.status, 200, reason: '$total: ${r.body}');
      expect(await totalOf(id), 124, reason: '$total');
    }
    expect((await put(id, [sent(a, 10000, 0.013)])).status, 422);
    expect((await w.db.getPurchaseInvoiceItems(id)).single.unitCost,
        closeTo(0.0124, 1e-9));
    expect((await w.db.getPartyById(w.supplierId))!.balance, 124);
    await w.expectSoundLedger();
  });

  test('host: paid in full by the shown total stays paid in full', () async {
    final a = await w.product();
    final id = await w.buy([line(a, 3, 10 / 3)], method: 'cash', paid: 10);
    await withdrawCostEdit();

    final r = await put(id, [sent(a, 3, 3.333, total: 9.999)],
        more: {'total': 9.999, 'paid': 9.999, 'paymentMethod': 'cash'});
    expect(r.status, 200);
    final after = (await w.db.getPurchaseInvoiceById(id))!;
    expect((after.total, after.paid, after.status), (10, 10, 'paid'));
    expect((await w.db.getPartyById(w.supplierId))!.balance, 0);
    await w.expectSoundLedger();
  });

  test('host: one product on two lines keeps each line its own cost', () async {
    final a = await w.product();
    final id = await w.buy([line(a, 1, 3.333), line(a, 3, 10 / 3)]);
    await withdrawCostEdit();
    final before = await w.books();

    final r = await put(id, [sent(a, 3, 3.333), sent(a, 1, 3.333)]);
    expect(r.status, 200);
    expect(r.body['changed'], isFalse);
    expect(await w.books(), before);
  });

  test('host, with the permission: no total repeats the cost, a total prices it',
      () async {
    final a = await w.product();
    final id = await w.buy([line(a, 3, 10 / 3)]);

    expect((await put(id, [sent(a, 6, 3.333)])).status, 200);
    expect(await totalOf(id), 20);
    expect(
        (await put(id, [sent(a, 6, 3.333, total: 19.998)],
                more: {'total': 19.998}))
            .status,
        200);
    expect(await totalOf(id), 19.998);
    await w.expectSoundLedger();
  });

  test('locally: the shown cost changes nothing, even with a new quantity',
      () async {
    final a = await w.product();
    final id = await w.buy([line(a, 3, 10 / 3)]);
    await withdrawCostEdit();
    final before = await w.books();
    List<PicPosInvoiceLine> Function(List<PicPosInvoiceLine>) at(double price,
            {double? qty}) =>
        (l) => [l.single.copyWith(unitPrice: price, quantity: qty)];

    expect(await w.resave(id, editLines: at(3.333)),
        PurchaseEditOutcome.unchanged);
    expect(await w.resave(id, editLines: at(3.333), notes: 'note'),
        PurchaseEditOutcome.textOnly);
    await expectLater(w.resave(id, editLines: at(3.334)),
        throwsA(isA<PurchaseCostEditForbidden>()));
    expect(await w.books(), before);

    expect(await w.resave(id, editLines: at(3.333, qty: 6)),
        PurchaseEditOutcome.reposted);
    expect(await totalOf(id), 20);
    await w.expectSoundLedger();
  });

  test('a new invoice at the last cost as shown is accepted', () async {
    final a = await w.product();
    await w.buy([line(a, 3, 10 / 3)]);
    await withdrawCostEdit();

    expect(await totalOf(await w.buy([line(a, 3, 10 / 3)])), 10);
    expect(await totalOf(await w.buy([line(a, 3, 3.333)])), 9.999);
    await expectLater(w.buy([line(a, 3, 3.34)]),
        throwsA(isA<PurchaseCostEditForbidden>()));
  });
}
