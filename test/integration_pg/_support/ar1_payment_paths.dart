// AR-1: every way of paying an invoice shares one ceiling (what is still open
// after returns) and one status rule. Driven through the real services; runs on
// SQLite (test/integration) and PostgreSQL.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_purchase_handler.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/sync/strategies/payment_allocation_sync_strategy.dart';
import 'package:shelf/shelf.dart';

import 'ar1_open_balance_scenarios.dart';
import 'ar1_return_cancel_flow.dart';

final _exceeds = throwsA(isA<StateError>().having(
    (e) => e.message, 'message', contains('PAYMENT_EXCEEDS_REMAINING')));

void paymentPathTests(Future<AppDatabase> Function() open) {
  late ReturnCancelFlow f;
  late AppDatabase db;

  Future<void> grant(List<String> codes) async {
    final roleId = (await (db.select(db.users)
              ..where((u) => u.id.equals(f.userId)))
            .getSingle())
        .roleId!;
    for (final code in codes) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(code))
            ..limit(1))
          .getSingle();
      await db.addPermissionToRole(roleId, perm.id);
    }
  }

  setUp(() async {
    db = await open();
    f = await ReturnCancelFlow.create(db);
    // Bought at 100 while the product's known cost is 60: the purchase cost
    // policy asks for purchases_cost_edit.
    await grant([PermissionCodes.purchasesCostEdit]);
    await db.adjustSafeBalance(f.safeId, 5000);
  });
  tearDown(() => f.container.dispose());

  Future<PurchaseInvoiceData> purchaseRow(int id) =>
      (db.select(db.purchaseInvoices)..where((i) => i.id.equals(id)))
          .getSingle();

  /// Buys 1000 (10 × 100) on credit, then returns [returned] units.
  Future<OpenBalanceCase> buy(double returned) async {
    final repo = f.container.read(purchasesRepositoryProvider);
    final supplier = await db.insertParty(PartiesCompanion.insert(
        name: 'supplier $returned',
        isCustomer: const Value(false),
        isSupplier: const Value(true)));
    final id = await repo.createInvoice(CreatePurchaseInvoiceParams(
      supplierId: supplier,
      warehouseId: f.warehouseId,
      paid: 0,
      paymentMethod: 'credit',
      userId: f.userId,
      items: [
        PurchaseItemParams(
            productId: f.productId,
            quantity: 10,
            unitCost: 100,
            salePrice: 0,
            taxRate: 0,
            taxAmount: 0),
      ],
    ));
    if (returned > 0) {
      final line =
          (await db.getPurchaseInvoiceItemsWithProduct(id)).single.item;
      await repo.processPurchaseReturn(
        invoice: (await db.getPurchaseInvoiceById(id))!,
        reason: 'ar1',
        returnItems: [
          PurchaseReturnItem(
              itemId: line.id,
              productId: line.productId,
              returnQuantity: returned,
              unitCost: line.unitCost,
              taxAmount: line.taxAmount,
              originalQuantity: line.quantity),
        ],
      );
    }
    return (
      partyId: supplier,
      invoiceId: id,
      supplier: true,
      open: 1000 - returned * 100,
      card: 1000 - returned * 100,
    );
  }

  test('a purchase payment stops at what the return left open', () async {
    final c = await buy(4);
    final repo = f.container.read(purchasesRepositoryProvider);
    final moves = (await db.select(db.safeTransactions).get()).length;
    final entries = (await db.select(db.journalEntries).get()).length;
    await expectLater(
        db.addPurchasePayment(
            invoiceId: c.invoiceId, amount: 1000, userId: f.userId),
        _exceeds);
    await expectLater(
        repo.recordPayment(c.invoiceId, 600.01, userId: f.userId), _exceeds);
    expect((await db.select(db.safeTransactions).get()).length, moves);
    expect((await db.select(db.journalEntries).get()).length, entries);
    expect((await purchaseRow(c.invoiceId)).paid, 0);
    expect((await db.getPartyById(c.partyId))!.balance, 600);

    await repo.recordPayment(c.invoiceId, 600, userId: f.userId);
    final paid = await purchaseRow(c.invoiceId);
    expect((paid.paid, paid.status), (600, 'partial_return'));
    expect((await db.getPartyById(c.partyId))!.balance, 0);
    expect(await db.getInvoiceOpenRemaining(c.invoiceId, supplier: true), 0);
  });

  test('a purchase without returns still goes partial, then paid', () async {
    final c = await buy(0);
    await db.addPurchasePayment(
        invoiceId: c.invoiceId, amount: 400, userId: f.userId);
    expect((await purchaseRow(c.invoiceId)).status, 'partial');
    await db.addPurchasePayment(
        invoiceId: c.invoiceId, amount: 600, userId: f.userId);
    expect((await purchaseRow(c.invoiceId)).status, 'paid');
  });

  test('a sales collection stops at what the return left open', () async {
    final c = await f.sell('collection');
    await f.returnUnits(c, 4);
    final repo = f.container.read(salesRepositoryProvider);
    await expectLater(
        db.addSalesPayment(
            invoiceId: c.invoiceId, amount: 1000, userId: f.userId),
        _exceeds);
    await expectLater(
        repo.recordPayment(c.invoiceId, 1000, userId: f.userId), _exceeds);
    await f.expectOpen(c, 600, 'refused');
    await repo.recordPayment(c.invoiceId, 200, userId: f.userId);
    await repo.recordPayment(c.invoiceId, 600, userId: f.userId);
    expect((await f.invoice(c)).status, 'partial_return');
    await f.expectOpen(c, 0, 'collected');

    // The whole invoice is collectable again once the return is cancelled.
    final d = await f.sell('collection after cancel');
    await f.returnUnits(d, 4);
    await f.cancelReturn(d);
    await repo.recordPayment(d.invoiceId, 1000, userId: f.userId);
    expect((await f.invoice(d)).status, 'paid');
    await f.expectOpen(d, 0, 'collected after cancel');
  });

  test('the server refuses both kinds with 422 and the same code', () async {
    await grant(
        [PermissionCodes.salesEdit, PermissionCodes.purchasesEdit]);
    Request request(Map<String, Object?> body) =>
        Request('POST', Uri.parse('http://localhost/api/payment'),
            body: jsonEncode({...body, 'userId': f.userId}),
            headers: {'content-type': 'application/json'},
            context: {ApiUserCtx.userIdKey: f.userId});
    Future<void> refused(Response response) async {
      final body = jsonDecode(await response.readAsString()) as Map;
      expect((response.statusCode, body['code']),
          (422, 'PAYMENT_EXCEEDS_REMAINING'));
    }

    final sale = await f.sell('api');
    await f.returnUnits(sale, 4);
    final sales = ApiSalesHandler(db, {});
    await refused(await sales.postSalesPayment(request(
        {'salesId': sale.invoiceId, 'amount': 700, 'globalId': 'ar1-s1'})));
    final taken = await sales.postSalesPayment(request(
        {'salesId': sale.invoiceId, 'amount': 600, 'globalId': 'ar1-s2'}));
    expect(taken.statusCode, 200, reason: await taken.readAsString());

    final bought = await buy(4);
    final purchases = ApiPurchaseHandler(db, {});
    await refused(await purchases.postPurchasePayment(request({
      'purchaseId': bought.invoiceId,
      'amount': 1000,
      'globalId': 'ar1-p1',
    })));
    final settled = {
      'purchaseId': bought.invoiceId,
      'amount': 600,
      'globalId': 'ar1-p2',
    };
    for (var i = 0; i < 2; i++) {
      final reply = await purchases.postPurchasePayment(request(settled));
      expect(reply.statusCode, 200,
          reason: 'send ${i + 1}: ${await reply.readAsString()}');
    }
    expect((await purchaseRow(bought.invoiceId)).paid, 600,
        reason: 'the replay was not applied twice');
  });

  test('replaying an allocation keeps the return status', () async {
    Future<void> replay(int invoiceId) async {
      final rows = await (db.select(db.paymentAllocations)
            ..where((a) => a.invoiceId.equals(invoiceId)))
          .get();
      await PaymentAllocationSyncStrategy(db).syncFromJson({
        'payment_allocations': [
          for (final a in rows)
            {
              'id': a.id,
              'paymentId': a.paymentId,
              'invoiceType': 'sales',
              'invoiceId': invoiceId,
              'allocatedAmount': a.allocatedAmount,
            },
        ],
      });
    }

    final returned = await f.sell('replay returned');
    await f.returnUnits(returned, 4);
    await f.allocate(returned, 600);
    await replay(returned.invoiceId);
    final r = await f.invoice(returned);
    expect((r.paid, r.status), (600, 'partial_return'));

    final plain = await f.sell('replay plain');
    await f.allocate(plain, 400);
    await replay(plain.invoiceId);
    expect((await f.invoice(plain)).status, 'partial');
    await f.allocate(plain, 600);
    await replay(plain.invoiceId);
    expect((await f.invoice(plain)).status, 'paid');
  });
}
