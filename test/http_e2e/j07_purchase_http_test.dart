// J7: purchases from the manager device (zero-cost bonus line, all-zero bonus invoice).
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/server_proxy.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';
void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late DevicePos mgr;
  setUpAll(() async {
    f = await PgFleet.build();
    // Owner decision: buying at a cost different from the last cost needs purchases_cost_edit.
    await f.grant('مدير فرع', ['purchases_cost_edit']);
    mgr = DevicePos(f, f.manager, 'manager');
    await f.signIn(f.manager, 'manager', kMgrPw);
  });
  tearDownAll(() => f.dispose());

  PurchaseItemParams item(int pid, double qty, double cost) => PurchaseItemParams(
      productId: pid, quantity: qty, unitCost: cost, salePrice: 100,
      taxRate: 0, taxAmount: 0);

  Future<int> buy(List<PurchaseItemParams> items, {String? ref, double paid = 0, String method = 'credit'}) async {
    await mgr.on();
    return mgr.container.read(purchasesRepositoryProvider).createInvoice(
        CreatePurchaseInvoiceParams(
            supplierId: f.supplierId, warehouseId: f.warehouseId, items: items,
            paid: paid, paymentMethod: method, supplierInvoiceNumber: ref,
            userId: mgr.userId, createdByUsername: 'manager'));
  }

  Future<Map<String, dynamic>> purchaseByRef(String ref) async => (await f.rows(
      "SELECT * FROM purchase_invoices WHERE supplier_invoice_number='$ref' AND NOT is_deleted")).single;

  test('J7.1 credit purchase with a ZERO-cost bonus line: internal PINV-n + '
      'supplier reference, stock +12, weighted cost includes the free units, JE balanced', () async {
    final stock0 = await f.stockOf(f.productA);
    final sup0 = await f.num1('SELECT balance FROM parties WHERE id=${f.supplierId}');
    await buy([item(f.productA, 10, 50), item(f.productA, 2, 0)], ref: 'SUP-INV-777');
    await f.quiesce();
    final p = await purchaseByRef('SUP-INV-777');
    expect(p['invoice_number'], matches(RegExp(r'^PINV-\d+$')), reason: 'internal serial, not the supplier ref');
    expect(p['supplier_invoice_number'], 'SUP-INV-777');
    expect((p['total'] as num).toDouble(), closeTo(500, 0.001));
    expect(await f.stockOf(f.productA), closeTo(stock0 + 12, 0.001));
    final items = await f.rows('SELECT * FROM purchase_invoice_items WHERE invoice_id=${p['id']}');
    expect(items.length, 2);
    expect(items.where((i) => (i['unit_cost'] as num) == 0).length, 1, reason: 'bonus line stored at zero cost');
    final je = await f.journalOf(['purchase', 'purchase_invoice'], p['id'] as int);
    expect(je.length, 1);
    expect((je.single['d'] as num).toDouble(), closeTo((je.single['c'] as num).toDouble(), 0.005));
    expect((je.single['d'] as num).toDouble(), closeTo(500, 0.01), reason: 'only the paid-for goods are valued');
    final sup1 = await f.num1('SELECT balance FROM parties WHERE id=${f.supplierId}');
    expect((sup1 - sup0).abs(), closeTo(500, 0.001), reason: 'supplier balance moves by the payable');
    // WAC: (1000*60 + 10*50 + 2*0) / 1012
    final cost = await f.num1('SELECT average_cost FROM inventory_balances '
        'WHERE product_id=${f.productA} AND warehouse_id=${f.warehouseId}');
    expect(cost, closeTo((1000 * 60 + 500) / (stock0 + 12), 0.5));
    expect(await mgr.d.db.select(mgr.d.db.syncOutbox).get(), isEmpty);
    await f.checkInvariants(ctx: 'J7.1');
  });

  test('J7.2 all-zero «بونص عيني» invoice (every line cost 0): accepted, stock +5, '
      'next internal serial, no unbalanced entry', () async {
    final stock0 = await f.stockOf(f.productB);
    final before = await f.rows("SELECT invoice_number FROM purchase_invoices ORDER BY id");
    await buy([item(f.productB, 5, 0)], ref: 'BONUS-1', paid: 0);
    await f.quiesce();
    final p = await purchaseByRef('BONUS-1');
    expect((p['total'] as num).toDouble(), closeTo(0, 0.001));
    expect(await f.stockOf(f.productB), closeTo(stock0 + 5, 0.001));
    final n1 = int.parse((before.last['invoice_number'] as String).split('-').last);
    final n2 = int.parse((p['invoice_number'] as String).split('-').last);
    expect(n2, n1 + 1, reason: 'consecutive internal serial');
    final je = await f.journalOf(['purchase', 'purchase_invoice'], p['id'] as int);
    expect(je.length, lessThanOrEqualTo(1));
    for (final j in je) {
      expect((j['d'] as num).toDouble(), closeTo((j['c'] as num).toDouble(), 0.005));
    }
    await f.checkInvariants(ctx: 'J7.2');
  });

  test('J7.3 cash purchase pays from the drawer; reference optional', () async {
    final cash0 = await f.num1('SELECT balance FROM safes WHERE id=${f.cashSafeId}');
    await buy([item(f.productB, 4, 25)], paid: 100, method: 'cash');
    await f.quiesce();
    final p = (await f.rows("SELECT * FROM purchase_invoices WHERE total=100 AND NOT is_deleted ORDER BY id DESC LIMIT 1")).single;
    expect(p['supplier_invoice_number'], anyOf(isNull, ''));
    expect(p['invoice_number'], matches(RegExp(r'^PINV-\d+$')));
    expect(await f.num1('SELECT balance FROM safes WHERE id=${f.cashSafeId}'), closeTo(cash0 - 100, 0.001));
    await f.checkInvariants(ctx: 'J7.3');
  });

  Map<String, dynamic> rawPurchase(String gid, List<Map<String, dynamic>> lines, {Map<String, dynamic> header = const {}}) => {
        'globalId': gid,
        'supplierId': f.supplierId,
        'warehouseId': f.warehouseId,
        'paid': 0,
        'paymentMethod': 'credit',
        'items': lines,
        ...header,
      };

  test('J7.4 DEFECT-071: a purchase sent WITHOUT totals/tax gets the SERVER figures', () async {
    await mgr.on();
    final id = await ServerProxy.instance.createPurchase(rawPurchase('j74-${DateTime.now().microsecondsSinceEpoch}', [
      {'productId': f.productA, 'quantity': 3.0, 'unitCost': 50.0},
    ]));
    expect(id, isNotNull);
    final inv = (await f.rows('SELECT * FROM purchase_invoices WHERE id=$id')).single;
    final line = (await f.rows('SELECT * FROM purchase_invoice_items WHERE invoice_id=$id')).single;
    final tax = (line['tax_amount'] as num).toDouble();
    expect(tax, closeTo(150 * (line['tax_rate'] as num).toDouble() / 100, 0.01));
    expect((line['total'] as num).toDouble(), closeTo(150 + tax, 0.01));
    expect((inv['total'] as num).toDouble(), closeTo(150 + tax, 0.01));
    expect((inv['tax'] as num).toDouble(), closeTo(tax, 0.01));
    await f.checkInvariants(ctx: 'J7.4');
  });

  test('J7.5 DEFECT-071: a TAMPERED total is refused 422 totals_mismatch and nothing is stored', () async {
    await mgr.on();
    final before = await f.count('purchase_invoices');
    final stock0 = await f.stockOf(f.productA);
    Object? err;
    try {
      await ServerProxy.instance.createPurchase(rawPurchase('j75-${DateTime.now().microsecondsSinceEpoch}', [
        {'productId': f.productA, 'quantity': 3.0, 'unitCost': 50.0, 'total': 1.0},
      ]));
    } catch (e) {
      err = e;
    }
    expect(err, isNotNull, reason: 'the server must refuse the tampered line total');
    expect('$err', anyOf(contains('totals_mismatch'), contains('422')));
    expect(await f.count('purchase_invoices'), before);
    expect(await f.stockOf(f.productA), closeTo(stock0, 0.001));
    await f.checkInvariants(ctx: 'J7.5');
  });}
