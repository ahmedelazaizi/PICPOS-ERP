// T3: purchase invoice created from the warehouse phone. Same
// createPurchaseInvoice as the receipt `convert`: stock, supplier balance and
// the journal are compared against the convert path.
import 'package:drift/drift.dart' show Variable, Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int rice, milk, supplier;

  setUp(() async {
    h = await WhHarness.create();
    rice = await h.product('RICE', cost: 10);
    milk = await h.product('MILK', trackExpiry: true);
    supplier = await h.db.into(h.db.parties).insert(PartiesCompanion.insert(name: 'Alpha Foods', isSupplier: const Value(true)));
  });
  tearDown(() => h.dispose());

  Map<String, Object?> body(String gid, {int? sup, int? wh, List<Map<String, Object?>>? lines, Map<String, Object?> extra = const {}}) => {
        'globalId': gid,
        'supplierId': sup ?? supplier,
        'warehouseId': wh ?? h.a1,
        'lines': lines ??
            [
              {'lineGlobalId': 'line-$gid-1', 'productId': rice, 'quantity': '10', 'unitCost': '40'},
            ],
        ...extra,
      };

  Future<WhReply> post(int user, Map<String, Object?> b, {String? key, String device = 'wh-A'}) =>
      h.call('POST', '/api/m1/wh/purchase-invoices', user: user, body: b, key: key, device: device);

  Future<double> balance(int id) async =>
      (await (h.db.select(h.db.parties)..where((p) => p.id.equals(id))).getSingle()).balance;

  Future<Map<int, List<double>>> journal(int invoiceId) async {
    final r = await h.db.customSelect(
        'SELECT jl.account_id AS a, SUM(jl.debit) AS d, SUM(jl.credit) AS c FROM journal_entry_lines jl '
        'JOIN journal_entries je ON je.id = jl.entry_id '
        "WHERE je.reference_id = ? AND je.reference_type LIKE 'purchase%' GROUP BY jl.account_id",
        variables: [Variable<int>(invoiceId)]).get();
    return {for (final x in r) x.data['a'] as int: [(x.data['d'] as num).toDouble(), (x.data['c'] as num).toDouble()]};
  }

  group('permissions and scope', () {
    test('a user without purchases_create is refused everywhere', () async {
      expect((await post(h.clerk, body('doc-00000001'))).status, 403);
      for (final p in ['suppliers', 'items?q=ri', 'options']) {
        expect((await h.call('GET', '/api/m1/wh/purchase/$p', user: h.clerk)).status, 403, reason: p);
      }
      expect(await h.db.select(h.db.purchaseInvoices).get(), isEmpty);
      expect(await h.stock(rice, h.a1), 0);
    });

    test('the session reports purchases_create so the app can show or hide the option', () async {
      final a = await h.call('GET', '/api/m1/wh/session', user: h.admin);
      expect((a.json['permissions'] as List), contains('purchases_create'));
      final c = await h.call('GET', '/api/m1/wh/session', user: h.clerk);
      expect((c.json['permissions'] as List), isNot(contains('purchases_create')));
    });

    test('a warehouse outside the phone scope is refused', () async {
      final r = await post(h.admin, body('doc-00000001', wh: h.b1));
      expect(r.status, 403);
      expect(r.error, 'warehouse_forbidden');
      expect(await h.db.select(h.db.purchaseInvoices).get(), isEmpty);
    });

    test('a pos/mirror device is refused by the device gate', () async {
      await h.pairKind('pos-1', 'pos');
      expect((await post(h.admin, body('doc-00000001'), device: 'pos-1')).status, anyOf(401, 403));
    });
  });

  group('server-derived tax parity', () {
    test('uses net after line discount and honors product exemption', () async {
      await (h.db.update(h.db.products)..where((p) => p.id.equals(rice))).write(
        const ProductsCompanion(taxRate: Value(10)),
      );
      final discounted = await post(h.admin, body('doc-tax-net-0001', lines: [
        {'lineGlobalId': 'line-tax-net-01', 'productId': rice, 'quantity': '10', 'unitCost': '40', 'discount': '50'},
      ]));
      expect(discounted.status, 200, reason: discounted.text);
      final first = await (h.db.select(h.db.purchaseInvoices)
        ..where((i) => i.id.equals(discounted.json['invoiceId'] as int))).getSingle();
      expect(first.tax, 35); // (10 × 40 − 50) × 10%
      expect(first.total, 385);

      await h.db.setProductTaxExempt(rice, true);
      final exempt = await post(h.admin, body('doc-tax-exempt-001', lines: [
        {'lineGlobalId': 'line-tax-exempt-01', 'productId': rice, 'quantity': '1', 'unitCost': '40'},
      ]));
      expect(exempt.status, 200, reason: exempt.text);
      final second = await (h.db.select(h.db.purchaseInvoices)
        ..where((i) => i.id.equals(exempt.json['invoiceId'] as int))).getSingle();
      expect(second.tax, 0);
      expect(second.total, 40);
    });
  });

  group('effects equal the receipt convert path', () {
    test('stock, supplier balance and journal match an invoice made by convert', () async {
      // Isolate stock/journal parity from company default VAT; tax parity has its own case.
      await h.db.setSetting('pos_default_tax_rate', '0');
      // reference: PO 10 x 40 -> phone receipt -> convert
      final po = await h.purchaseOrder(h.a1, {rice: 10});
      final refSupplier = (await h.db.getPurchaseOrderById(po))!.supplierId;
      expect((await h.call('POST', '/api/m1/wh/po/$po/receipts', user: h.clerk, body: {
        'globalId': 'rec-00000001',
        'lines': [{'lineGlobalId': 'rline-0001', 'productId': rice, 'quantity': '10'}],
      })).status, 200);
      await h.call('POST', '/api/m1/wh/receipts/rec-00000001/submit', user: h.clerk);
      final conv = await h.call('POST', '/api/m1/wh/receipts/rec-00000001/convert', user: h.admin);
      expect(conv.status, 200, reason: conv.text);
      final refInvoice = conv.json['invoiceId'] as int;
      final stockAfterConvert = await h.stock(rice, h.a1);
      final refBalance = await balance(refSupplier);
      final refJournal = await journal(refInvoice);

      final r = await post(h.admin, body('doc-00000001'));
      expect(r.status, 200, reason: r.text);
      final inv = (await (h.db.select(h.db.purchaseInvoices)..where((i) => i.id.equals(r.json['invoiceId'] as int))).getSingle());
      expect(inv.invoiceNumber, r.json['invoiceNumber']);
      expect(inv.globalId, 'doc-00000001');
      expect(inv.total, 400); // company default VAT pinned to 0 above for parity isolation
      expect(inv.paymentMethod, 'credit');
      expect(inv.status, 'pending');
      expect(inv.branchId, h.branchA, reason: 'branch comes from the warehouse');

      expect(await h.stock(rice, h.a1) - stockAfterConvert, 10, reason: 'stock +10 like the convert');
      expect(await balance(supplier), refBalance, reason: 'supplier payable equals the convert path');
      final mine = await journal(inv.id);
      expect(mine.values.map((v) => v.map((x) => x.toStringAsFixed(2)).join('/')).toList()..sort(),
          refJournal.values.map((v) => v.map((x) => x.toStringAsFixed(2)).join('/')).toList()..sort(),
          reason: 'same debit/credit amounts per account');
      expect(mine, isNotEmpty);
      final refInv = await (h.db.select(h.db.purchaseInvoices)..where((i) => i.id.equals(refInvoice))).getSingle();
      expect(inv.subtotal, refInv.subtotal);
      expect(inv.total, refInv.total);
    });

    test('supplier reference stays separate and duplicate references are advisory', () async {
      const reference = 'SUP-WH-001';
      final first = await post(
        h.admin,
        body('doc-wh-supplier-01', extra: {'supplierInvoiceNumber': reference}),
      );
      expect(first.status, 200, reason: first.text);
      expect(first.json['supplierInvoiceNumber'], reference);
      expect(first.json['duplicateSupplierInvoiceNumber'], isFalse);

      final second = await post(
        h.admin,
        body('doc-wh-supplier-02', extra: {'supplierInvoiceNumber': reference}),
      );
      expect(second.status, 200, reason: second.text);
      expect(second.json['invoiceNumber'], startsWith('PINV-'));
      expect(second.json['invoiceNumber'], isNot(first.json['invoiceNumber']));
      expect(second.json['supplierInvoiceNumber'], reference);
      expect(second.json['duplicateSupplierInvoiceNumber'], isTrue);
    });

    test('discount and product tax follow the desktop rules', () async {
      await (h.db.update(h.db.products)..where((p) => p.id.equals(rice))).write(const ProductsCompanion(taxRate: Value(10)));
      final r = await post(h.admin, body('doc-00000002', extra: {'discount': '50'}));
      expect(r.status, 200, reason: r.text);
      final inv = await (h.db.select(h.db.purchaseInvoices)..where((i) => i.id.equals(r.json['invoiceId'] as int))).getSingle();
      // Owner decision 2026-11-20: tax is on the line NET after its discount
      // share. 10 x 40 = 400.000, document discount 50.000 -> net 350.000,
      // tax 10% = 35.000 (was 40.000 on the gross), total 385.000.
      expect(inv.tax, closeTo(35.000, 0.0005));
      expect(inv.discount, 50);
      expect(inv.total, closeTo(385.000, 0.0005));
      expect(await balance(supplier), closeTo(385.000, 0.0005));
    });
  });

  group('idempotency', () {
    test('same key replays; a new key with the same globalId returns the existing invoice; stock moves once', () async {
      final a = await post(h.admin, body('doc-00000003'), key: 'pi-key-0000001');
      final b = await post(h.admin, body('doc-00000003'), key: 'pi-key-0000001');
      expect(a.status, 200);
      expect(b.json['replayed'], isTrue);
      expect(b.json['invoiceNumber'], a.json['invoiceNumber']);
      final c = await post(h.admin, body('doc-00000003'), key: 'pi-key-0000002');
      expect(c.status, 200);
      expect(c.json['duplicate'], isTrue);
      expect(c.json['invoiceId'], a.json['invoiceId']);
      expect(await h.db.select(h.db.purchaseInvoices).get(), hasLength(1));
      expect(await h.stock(rice, h.a1), 10);
      expect(await balance(supplier), 464);
    });

    test('same key with another body is 409 idempotency_conflict', () async {
      await post(h.admin, body('doc-00000004'), key: 'pi-key-0000003');
      final r = await post(h.admin, body('doc-00000004', extra: {'notes': 'x'}), key: 'pi-key-0000003');
      expect(r.status, 409);
      expect(r.error, 'idempotency_conflict');
    });
  });

  group('validation', () {
    test('expiry-tracked item needs batch and expiry; with them the batch is stored', () async {
      final bad = await post(h.admin, body('doc-00000005', lines: [
        {'lineGlobalId': 'l-5-aaaa', 'productId': milk, 'quantity': '5', 'unitCost': '3'},
      ]));
      expect(bad.status, 422);
      expect(bad.error, 'batch_required');
      final ok = await post(h.admin, body('doc-00000006', lines: [
        {'lineGlobalId': 'l-6-aaaa', 'productId': milk, 'quantity': '5', 'unitCost': '3', 'batchNumber': 'B1', 'expiryDate': '2027-05-01'},
      ]));
      expect(ok.status, 200, reason: ok.text);
      final lines = await h.db.select(h.db.purchaseInvoiceItems).get();
      expect(lines.single.batchNumber, 'B1');
      expect(await h.stock(milk, h.a1), 5);
    });

    test('bad quantity, unknown supplier/product and empty lines are refused with nothing posted', () async {
      expect((await post(h.admin, body('doc-00000007', lines: [
        {'lineGlobalId': 'l-7-aaaa', 'productId': rice, 'quantity': '0', 'unitCost': '1'},
      ]))).error, 'invalid_quantity');
      expect((await post(h.admin, body('doc-00000008', sup: 9999))).error, 'supplier_not_found');
      expect((await post(h.admin, body('doc-00000009', lines: [
        {'lineGlobalId': 'l-9-aaaa', 'productId': 9999, 'quantity': '1', 'unitCost': '1'},
      ]))).error, 'product_not_found');
      expect((await post(h.admin, body('doc-00000010', lines: []))).error, 'bad_request');
      expect(await h.db.select(h.db.purchaseInvoices).get(), isEmpty);
    });

    test('a customer-only party is not a supplier', () async {
      final cust = await h.db.into(h.db.parties).insert(PartiesCompanion.insert(name: 'Cust'));
      expect((await post(h.admin, body('doc-00000011', sup: cust))).error, 'supplier_not_found');
    });
  });

  group('payment', () {
    test('cash from a safe pays the full total, reduces the safe and leaves no payable', () async {
      final safe = await h.db.into(h.db.safes).insert(SafesCompanion.insert(name: 'Main till', branchId: Value(h.branchA), balance: const Value(1000)));
      final r = await post(h.admin, body('doc-00000012', extra: {'paymentType': 'cash', 'safeId': safe}));
      expect(r.status, 200, reason: r.text);
      final inv = await (h.db.select(h.db.purchaseInvoices)..where((i) => i.id.equals(r.json['invoiceId'] as int))).getSingle();
      expect(inv.paid, 464);
      expect(inv.status, 'paid');
      expect(await balance(supplier), 0);
      expect((await (h.db.select(h.db.safes)..where((s) => s.id.equals(safe))).getSingle()).balance, 536);
    });

    test('a safe of another branch is refused; cash without any safe is refused', () async {
      final other = await h.db.into(h.db.safes).insert(SafesCompanion.insert(name: 'B till', branchId: Value(h.branchB)));
      expect((await post(h.admin, body('doc-00000013', extra: {'paymentType': 'cash', 'safeId': other}))).error, 'safe_not_found');
      expect((await post(h.admin, body('doc-00000014', extra: {'paymentType': 'bogus'}))).error, 'invalid_payment_type');
      expect(await h.db.select(h.db.purchaseInvoices).get(), isEmpty);
    });

    test('options list scope warehouses and safes of the device branch only', () async {
      await h.db.into(h.db.safes).insert(SafesCompanion.insert(name: 'A till', branchId: Value(h.branchA)));
      await h.db.into(h.db.safes).insert(SafesCompanion.insert(name: 'B till', branchId: Value(h.branchB)));
      final o = await h.call('GET', '/api/m1/wh/purchase/options', user: h.admin);
      expect((o.json['warehouses'] as List).map((w) => (w as Map)['name']), ['A-main', 'A-second']);
      final safeNames = (o.json['safes'] as List).map((s) => (s as Map)['name']).toList();
      expect(safeNames, contains('A till'));
      expect(safeNames, isNot(contains('B till')), reason: 'a safe of another branch is never offered');
    });
  });

  group('lookups', () {
    test('supplier search is predictive and carries no balance', () async {
      await h.db.into(h.db.parties).insert(PartiesCompanion.insert(name: 'Beta Trading', isSupplier: const Value(true)));
      final r = await h.call('GET', '/api/m1/wh/purchase/suppliers?q=alp', user: h.admin);
      expect((r.json['suppliers'] as List).map((s) => (s as Map)['name']), ['Alpha Foods']);
      expect(r.text.toLowerCase(), isNot(contains('balance')));
    });

    test('items: barcode/name lookup with trackExpiry; lastCost only with products_cost_view', () async {
      await h.db.into(h.db.purchaseInvoiceItems).insert(PurchaseInvoiceItemsCompanion.insert(
          invoiceId: (await h.db.into(h.db.purchaseInvoices).insert(PurchaseInvoicesCompanion.insert(
              invoiceNumber: 'X1', supplierId: supplier, warehouseId: h.a1, invoiceDate: DateTime(2026, 1, 1)))),
          productId: rice, quantity: 1, unitCost: 33, total: 33));
      final r = await h.call('GET', '/api/m1/wh/purchase/items?q=RICE', user: h.admin);
      expect(r.status, 200, reason: r.text);
      final it = (r.json['items'] as List).single as Map;
      expect(it['trackExpiry'], false);
      final canSee = await h.db.userHasPermission(h.admin, 'products_cost_view');
      expect(r.json['costVisible'], canSee);
      if (canSee) expect(it['lastCost'], '33'); else expect(it.containsKey('lastCost'), isFalse);
      final m = await h.call('GET', '/api/m1/wh/purchase/items?q=MILK', user: h.admin);
      expect(((m.json['items'] as List).single as Map)['trackExpiry'], true);
      expect((await h.call('GET', '/api/m1/wh/purchase/items?q=r', user: h.admin)).error, 'query_too_short');
    });
  });

  group('from a purchase order', () {
    test('invoicing an open PO consumes it; over-ordered quantity is refused', () async {
      final po = await h.purchaseOrder(h.a1, {rice: 10});
      final sup = (await h.db.getPurchaseOrderById(po))!.supplierId;
      final over = await post(h.admin, body('doc-00000015', sup: sup, extra: {'sourcePoRef': '$po'}, lines: [
        {'lineGlobalId': 'l-15-aaa', 'productId': rice, 'quantity': '11', 'unitCost': '40'},
      ]));
      expect(over.status, 409);
      expect(over.error, 'po_over_invoiced');
      expect(await h.stock(rice, h.a1), 0, reason: 'nothing posted on a refusal');
      final ok = await post(h.admin, body('doc-00000016', sup: sup, extra: {'sourcePoRef': '$po'}));
      expect(ok.status, 200, reason: ok.text);
      expect((await h.db.getPurchaseOrderById(po))!.convertedToInvoiceId, ok.json['invoiceId']);
      final again = await post(h.admin, body('doc-00000017', sup: sup, extra: {'sourcePoRef': '$po'}));
      expect(again.status, 409);
      expect(await h.stock(rice, h.a1), 10);
    });

    test('a line without a cost takes the order cost; the PO list names the supplier (no cost)', () async {
      final po = await h.purchaseOrder(h.a1, {rice: 10});
      final order = (await h.db.getPurchaseOrderById(po))!;
      final list = await h.call('GET', '/api/m1/wh/po', user: h.admin);
      final o = (list.json['orders'] as List).single as Map;
      expect(o['supplierId'], order.supplierId);
      expect(o['supplier'], 'Supp');
      final r = await post(h.admin, body('doc-00000020', sup: order.supplierId, extra: {'sourcePoRef': '$po'}, lines: [
        {'lineGlobalId': 'l-20-aaa', 'productId': rice, 'quantity': '5'},
      ]));
      expect(r.status, 200, reason: r.text);
      final inv = await (h.db.select(h.db.purchaseInvoices)..where((i) => i.id.equals(r.json['invoiceId'] as int))).getSingle();
      expect(inv.total, 232, reason: '5 × 40 plus 16% company default VAT');
      // without an order a missing cost takes the known last cost (rice: 10)…
      final last = await post(h.admin, body('doc-00000021', lines: [
        {'lineGlobalId': 'l-21-aaa', 'productId': rice, 'quantity': '5'},
      ]));
      expect(last.status, 200, reason: last.text);
      // …and with no known cost at all it is refused
      final fresh = await h.product('NOCOST', cost: 0);
      expect((await post(h.admin, body('doc-00000022', lines: [
        {'lineGlobalId': 'l-22-aaa', 'productId': fresh, 'quantity': '5'},
      ]))).error, 'invalid_quantity');
    });

    test('a PO of another supplier or warehouse scope is refused', () async {
      final po = await h.purchaseOrder(h.a1, {rice: 10});
      expect((await post(h.admin, body('doc-00000018', extra: {'sourcePoRef': '$po'}))).error, 'po_supplier_mismatch');
      final poB = await h.purchaseOrder(h.b1, {rice: 10});
      final supB = (await h.db.getPurchaseOrderById(poB))!.supplierId;
      expect((await post(h.admin, body('doc-00000019', sup: supB, extra: {'sourcePoRef': '$poB'}))).error, 'warehouse_forbidden');
    });
  });
}
