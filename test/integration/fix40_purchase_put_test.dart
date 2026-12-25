// FIX-40 / E-1 and P-1 on the host: PUT /api/purchases/<id> says whether it
// changed anything, and refuses an edit that undoes a voucher's allocation.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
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

  Future<(int, Map<String, dynamic>)> put(int id, int product,
      {required double qty,
      required double cost,
      double paid = 0,
      double? total,
      String? notes}) async {
    final res = await ApiPurchaseHandler(w.db, {}).putPurchase(
      Request(
        'PUT',
        Uri.parse('http://localhost:8080/api/purchases/$id'),
        context: {ApiUserCtx.userIdKey: w.userId},
        body: json.encode({
          'supplierId': w.supplierId,
          'warehouseId': w.warehouseId,
          'paid': paid,
          'paymentMethod': 'credit',
          'notes': notes,
          'supplierInvoiceNumber':
              (await w.db.getPurchaseInvoiceById(id))!.supplierInvoiceNumber,
          'total': ?total,
          'items': [
            {'productId': product, 'quantity': qty, 'unitCost': cost, 'taxRate': 0},
          ],
        }),
      ),
      '$id',
    );
    return (
      res.statusCode,
      json.decode(await res.readAsString()) as Map<String, dynamic>
    );
  }

  Future<(int, int)> bought(double qty, double cost) async {
    final product = await w.product();
    final id = await w.buy([
      PicPosInvoiceLine(
          productId: product, productName: 'p', quantity: qty, unitPrice: cost),
    ]);
    return (id, product);
  }

  test('changed is false only when nothing was written', () async {
    final (id, product) = await bought(10000, 0.0124);
    final before = await w.books();
    // The stored unit cost comes back rounded, with no total: an echo.
    var (status, body) = await put(id, product, qty: 10000, cost: 0.012);
    expect((status, body['success'], body['changed']), (200, true, false));
    expect(await w.books(), before);

    (status, body) =
        await put(id, product, qty: 10000, cost: 0.012, notes: 'note');
    expect((status, body['changed']), (200, true));
    expect(await w.books(), before);

    // With its total it is a price: 10000 × 0.012.
    (status, body) = await put(id, product,
        qty: 10000, cost: 0.012, total: 120, notes: 'note');
    expect((status, body['changed']), (200, true));
    expect((await w.db.getPurchaseInvoiceById(id))!.total, 120);
    await w.expectSoundLedger();
  });

  test('an edit below what a voucher settled is a final 409', () async {
    final (id, product) = await bought(10, 100);
    final safe = (await w.db.getDefaultSafeByType('cash'))!.id;
    await w.db.recordVoucherAllocations(
      paymentNumber: 'FIX40-PUT',
      paymentDate: DateTime.now(),
      amount: 1000,
      paymentMethod: 'cash',
      safeId: safe,
      paymentType: 'payment',
      partyId: w.supplierId,
      allocations: [(invoiceType: 'purchase', invoiceId: id, amount: 1000)],
    );
    final before = await w.books();
    final (status, body) =
        await put(id, product, qty: 9, cost: 100, paid: 900);
    expect(status, 409);
    expect('${body['error']}', contains('1000.000'));
    expect(await w.books(), before);
  });
}