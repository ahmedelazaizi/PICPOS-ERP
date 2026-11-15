// J6: sales return and exchange from a device, over HTTP, on PG.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';
void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late DevicePos mgr;
  setUpAll(() async {
    f = await PgFleet.build();
    mgr = DevicePos(f, f.manager, 'manager');
    await f.signIn(f.manager, 'manager', kMgrPw);
    await mgr.openShift(opening: 0);
    await eventually(() async => (await f.count('shifts')) > 0);
  });
  tearDownAll(() => f.dispose());

  Future<ProductEntity> entity(int id) async {
    final p = (await f.manager.db.getProductById(id))!;
    return ProductEntity(
        id: p.id, name: p.name, code: p.code, salePrice: p.salePrice,
        costPrice: p.costPrice, currentStock: p.currentStock,
        minStock: p.minStock, trackInventory: p.trackInventory);
  }

  Future<double> drawer() => f.num1('SELECT balance FROM safes WHERE id=${f.cashSafeId}');

  test('J6.0 a stock branch manager (holds pos_return/pos_exchange, the codes the POS checks) '
      'can return a sale from his device without an extra owner grant', () async {
    final r = await mgr.sell(items: [mgr.lineA()]);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await f.quiesce();
    await mgr.on();
    final local = (await f.manager.db.getSalesInvoiceById((r as SaleSuccess).invoiceId))!;
    final item = (await f.manager.db.getSalesInvoiceItems(local.id)).first;
    Object? err;
    try {
      await mgr.container.read(returnsRepositoryProvider).processSalesReturn(
          invoice: local, returnQuantities: {item.id: 1},
          productCache: {f.productA: await entity(f.productA)},
          reason: 'stock role', userId: mgr.userId, userName: 'manager');
    } catch (e) {
      err = e;
    }
    expect(err, isNull, reason: 'server route needs sales_return_create which no stock role holds: $err');
  });

  test('J6.1 partial return of a cash sale: stock back, cash out of the drawer, '
      'balanced reversal; an over-return is refused', () async {
    // Owner decision for the rest of the journey (J6.0 pins the default gap).
    await f.grant('مدير فرع', ['sales_return_create']);
    final r = await mgr.sell(items: [mgr.lineA(qty: 3)]);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    final srv = (await mgr.serverRowOf(r))!;
    await f.quiesce();
    final stock0 = await f.stockOf(f.productA);
    final cash0 = await drawer();
    final retDocs0 = await f.count('sales_invoices', "sale_type='return'");

    await mgr.on();
    final local = (await f.manager.db.getSalesInvoiceById((r as SaleSuccess).invoiceId))!;
    final item = (await f.manager.db.getSalesInvoiceItems(local.id)).first;
    final repo = mgr.container.read(returnsRepositoryProvider);
    final ok = await repo.processSalesReturn(
        invoice: local, returnQuantities: {item.id: 1},
        productCache: {f.productA: await entity(f.productA)},
        reason: 'http e2e', userId: mgr.userId, userName: 'manager');
    expect(ok, isTrue);
    await f.quiesce();
    expect(await f.stockOf(f.productA), closeTo(stock0 + 1, 0.001), reason: 'stock restored on the server');
    final litems = (await f.manager.db.getSalesInvoiceItems(local.id))
        .map((i) => 'id=${i.id} p=${i.productId} q=${i.quantity} unit=${i.unitPrice} disc=${i.discount}').toList();
    final sitems = await f.rows('SELECT id, product_id, quantity, unit_price, discount FROM sales_invoice_items WHERE invoice_id=${srv['id']}');
    final dbg = await f.rows('SELECT id, safe_id, transaction_type, amount, reference_type, reference_id, description FROM safe_transactions '
        'WHERE safe_id=${f.cashSafeId} ORDER BY id');
    final jl = await f.rows("SELECT e.id, e.reference_type, e.reference_id, a.code, l.debit, l.credit FROM journal_entries e "
        "JOIN journal_entry_lines l ON l.entry_id=e.id JOIN accounts a ON a.id=l.account_id WHERE e.reference_type NOT IN ('sale','sales_invoice') ORDER BY e.id");
    expect(await drawer(), closeTo(cash0 - 100, 0.001), reason: 'refund left the drawer; cash0=$cash0 localItems=$litems serverItems=$sitems safe_tx=$dbg returnJE=$jl');
    final retDocs = await f.count('sales_invoices', "sale_type='return'");
    // the return is either its own document or the original flipped (shape A)
    // - either way the ledger must stay balanced and carry the reversal
    expect(retDocs >= retDocs0, isTrue);
    await f.checkInvariants(ctx: 'J6.1');

    // over-return: 1 returned + 3 now > 3 sold -> refused, server unchanged
    final stock1 = await f.stockOf(f.productA);
    Object? err;
    var ok2 = false;
    try {
      ok2 = await repo.processSalesReturn(
          invoice: (await f.manager.db.getSalesInvoiceById(local.id))!,
          returnQuantities: {item.id: 3},
          productCache: {f.productA: await entity(f.productA)},
          reason: 'over', userId: mgr.userId, userName: 'manager');
    } catch (e) {
      err = e;
    }
    await f.quiesce();
    expect(ok2 == false || err != null, isTrue, reason: 'over-return must be refused');
    expect(await f.stockOf(f.productA), closeTo(stock1, 0.001), reason: 'no extra stock on the server');
    expect(srv['id'], isNotNull);
  });

  test('J6.2 exchange: return 1xA (100), take 2xB (100): two documents, net 0 '
      'in the drawer, stock A +1 / B -2', () async {
    // DEFECT-060: a client device does NOT mirror inventory_balances
    // (client-isolated); the availability check is the server's, so no
    // local-balance precondition here.
    final r = await mgr.sell(items: [mgr.lineA()]);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await f.quiesce();
    final a0 = await f.stockOf(f.productA);
    final b0 = await f.stockOf(f.productB);
    final cash0 = await drawer();
    final inv0 = await f.count('sales_invoices');

    await mgr.on();
    final local = (await f.manager.db.getSalesInvoiceById((r as SaleSuccess).invoiceId))!;
    final item = (await f.manager.db.getSalesInvoiceItems(local.id)).first;
    final res = await mgr.container.read(exchangeRepositoryProvider).processExchange(
        originalInvoice: local,
        returnQuantities: {item.id: 1},
        returnProductCache: {f.productA: await entity(f.productA)},
        replacementItems: [mgr.lineB(qty: 2)],
        warehouseId: f.warehouseId,
        userId: mgr.userId,
        userName: 'manager',
        taxEnabled: false,
        branchId: f.branch1,
        reason: 'http e2e exchange');
    await f.quiesce();
    expect(res.saleTotal, closeTo(100, 0.001));
    expect(await f.stockOf(f.productA), closeTo(a0 + 1, 0.001));
    expect(await f.stockOf(f.productB), closeTo(b0 - 2, 0.001));
    expect(await drawer(), closeTo(cash0, 0.001), reason: 'equal exchange: net zero in the drawer');
    expect(await f.count('sales_invoices'), greaterThan(inv0), reason: 'the sale leg is a stored document');
    expect(await f.manager.db.select(f.manager.db.syncOutbox).get(), isEmpty);
    await f.checkInvariants(ctx: 'J6.2');
  });
}
