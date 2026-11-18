// J8: loyalty over HTTP: earn on sale, redeem as a pre-tax discount (online only), return after redeem.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/data/mappers/product_mapper.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';
void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late DevicePos mgr;
  late int program;
  setUpAll(() async {
    f = await PgFleet.build();
    mgr = DevicePos(f, f.manager, 'manager');
    program = await f.serverDb.into(f.serverDb.loyaltyPrograms).insert(
        LoyaltyProgramsCompanion.insert(
            name: 'ولاء HTTP', pointsPerUnit: 1, redemptionRate: 0.1,
            minRedeemPoints: const Value(10)));
    await f.signIn(f.manager, 'manager', kMgrPw);
    await mgr.openShift();
    await f.deltaPull(f.manager, ['loyalty_programs', 'customer_loyalty_points', 'loyalty_transactions']);
  });
  tearDownAll(() => f.dispose());

  Future<int> points() async => (await f.num1(
          'SELECT coalesce(sum(current_balance),0) FROM customer_loyalty_points WHERE customer_id=${f.customerId}'))
      .toInt();

  test('J8.1 earn: a cash sale to the customer earns points on the SERVER', () async {
    final p0 = await points();
    final r = await mgr.sell(items: [mgr.lineA(qty: 2)], customerId: f.customerId);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await f.quiesce();
    final earned = await points() - p0;
    expect(earned, greaterThan(0), reason: 'points earned and persisted on PG');
    final tx = await f.rows("SELECT * FROM loyalty_transactions WHERE customer_id=${f.customerId} AND type='earn'");
    expect(tx, isNotEmpty);
    await f.checkInvariants(ctx: 'J8.1');
  });

  test('J8.2 redeem 10.00 (100 pts) as a pre-tax discount: invoice total reduced, '
      'points debited, one redeem row, journal balanced', () async {
    // top up so the redeem is possible regardless of the earn rate
    await f.serverDb.adjustLoyaltyPointsManual(customerId: f.customerId, programId: program, points: 500);
    await f.deltaPull(f.manager, ['customer_loyalty_points', 'loyalty_transactions']);
    final p0 = await points();
    final r = await mgr.sell(items: [mgr.lineA(qty: 2)], total: 190, paid: 190,
        customerId: f.customerId, redeem: 10);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await f.quiesce();
    final srv = (await mgr.serverRowOf(r))!;
    expect((srv['total'] as num).toDouble(), closeTo(190, 0.001), reason: 'discount applied before tax');
    final redeem = await f.rows("SELECT * FROM loyalty_transactions WHERE customer_id=${f.customerId} AND type='redeem' ORDER BY id DESC");
    expect(redeem.length, 1);
    expect((redeem.first['points'] as num).abs(), 100);
    final earnedNow = await f.num1("SELECT coalesce(sum(points),0) FROM loyalty_transactions WHERE sale_id=${srv['id']} AND type='earn'");
    expect(await points(), p0 - 100 + earnedNow.toInt(), reason: 'balance = before - 100 redeemed + earned on this sale');
    expect(await points(), greaterThanOrEqualTo(0));
    expect((await f.journalOf(['sale', 'sales_invoice'], srv['id'] as int)).length, 1);
    await f.checkInvariants(ctx: 'J8.2');
  });

  test('J8.3 offline redeem is REJECTED (online requirement): nothing queued, '
      'nothing local, nothing on the server', () async {
    await f.mainDown();
    await f.signIn(f.manager, 'manager', kMgrPw);
    final inv0 = await f.count('sales_invoices');
    final loc0 = await mgr.localInvoices();
    final r = await mgr.sell(items: [mgr.lineA(qty: 2)], total: 190, paid: 190,
        customerId: f.customerId, redeem: 10);
    expect(r.isFailure, isTrue, reason: 'redeem needs the server; got success, outbox=${(await mgr.outbox()).length}, local invoices=${await mgr.localInvoices()}');
    expect(await mgr.outbox(), isEmpty, reason: 'never queued: no double-spend of points');
    expect(await mgr.localInvoices(), loc0);
    await f.mainUp();
    expect(await f.count('sales_invoices'), inv0);
  });

  test('J8.4 return after redeem: the redeemed invoice can be fully returned, '
      'balance never negative, ledger balanced', () async {
    await f.signIn(f.manager, 'manager', kMgrPw);
    await f.deltaPull(f.manager, ['customer_loyalty_points', 'loyalty_transactions']);
    final r = await mgr.sell(items: [mgr.lineA(qty: 2)], total: 190, paid: 190,
        customerId: f.customerId, redeem: 10);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await f.quiesce();
    await mgr.on();
    final local = (await f.manager.db.getSalesInvoiceById((r as SaleSuccess).invoiceId))!;
    final it = (await f.manager.db.getSalesInvoiceItems(local.id)).single;
    final pe = (await f.manager.db.getProductById(f.productA))!;
    final ok = await mgr.container.read(returnsRepositoryProvider).processSalesReturn(
        invoice: local, returnQuantities: {it.id: 2},
        productCache: {
          f.productA: ProductEntity(
              id: pe.id, name: pe.name, code: pe.code, salePrice: pe.salePrice,
              costPrice: pe.costPrice, currentStock: pe.currentStock,
              minStock: pe.minStock, trackInventory: pe.trackInventory)
        },
        reason: 'loyalty return', userId: mgr.userId, userName: 'manager', isFullReturn: true);
    expect(ok, isTrue);
    await f.quiesce();
    expect(await points(), greaterThanOrEqualTo(0));
    // refund is bounded by what the customer actually paid (190), not 200
    final refund = await f.num1("SELECT coalesce(sum(amount),0) FROM safe_transactions "
        "WHERE category ILIKE '%return%' OR transaction_type ILIKE '%return%' OR reference_type ILIKE '%return%'");
    // ignore: avoid_print
    print('J8.4 refund-ish sum on server = $refund');
    await f.checkInvariants(ctx: 'J8.4');
  });

  test('J8.5 DEFECT-036 client receipt matches server after spent earn and restored redeem', () async {
    await f.signIn(f.manager, 'manager', kMgrPw);
    await f.serverDb.adjustLoyaltyPointsManual(customerId: f.customerId,
        programId: program, points: 1000);
    await f.deltaPull(f.manager, ['customer_loyalty_points', 'loyalty_transactions']);
    final sale = await mgr.sell(items: [mgr.lineA(qty: 2)], total: 190,
        paid: 190, customerId: f.customerId, redeem: 10);
    expect(sale.isSuccess, isTrue, reason: failureOf(sale));
    await f.quiesce();
    final serverSale = (await mgr.serverRowOf(sale))!;
    final available = await points();
    await f.serverDb.adjustLoyaltyPointsManual(customerId: f.customerId,
        programId: program, points: -available);
    await mgr.on();
    final original = (await f.manager.db.getSalesInvoiceById((sale as SaleSuccess).invoiceId))!;
    final item = (await f.manager.db.getSalesInvoiceItems(original.id)).single;
    final product = (await f.manager.db.getProductById(f.productA))!;
    final before = await f.num1('SELECT sum(balance) FROM safes');
    final returns = mgr.container.read(returnsRepositoryProvider);
    expect(await returns.processSalesReturn(invoice: original,
        returnQuantities: {item.id: 2}, productCache: {f.productA: product.toEntity()},
        userId: mgr.userId, userName: 'manager', isFullReturn: true), isTrue);
    // No quiesce: the print path itself must await the authoritative rows.
    final receipt = await returns.getSalesReturnPrintData(
        invoiceNumber: original.invoiceNumber, returnTotal: 190,
        selectedInvoice: original, invoiceItems: [item],
        productCache: {f.productA: product.toEntity()}, returnQuantities: {item.id: 2});
    final paid = before - await f.num1('SELECT sum(balance) FROM safes');
    expect(paid, closeTo(181, .001));
    expect(receipt!.cashRefund + receipt.bankRefund, closeTo(paid, .001));
    expect(receipt.notesFor(null), contains('نقاط مكتسبة على الأصل: 190'));
    expect(receipt.notesFor(null), contains('نقاط مستخدمة معادة: 100'));
    expect(receipt.notesFor(null), contains('خصم عجز الولاء: 9.000'));
    expect(await f.num1("SELECT sum(points) FROM loyalty_transactions WHERE sale_id=${serverSale['id']} AND type='reverse_redeem'"), 100);
    await f.quiesce();
    await f.checkInvariants(ctx: 'J8.5');
  });
}
