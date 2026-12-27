// DEFECT-076: phone quantity is independent of the per-sale-unit factor.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/api/api_sales_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart' as shelf;

import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LanHost host;
  late HostFixture fixture;
  late LanDevice phone;
  late int productId, cartonProductId, warehouseId, safeId;
  var sequence = 0;
  late int terminalId;

  setUpAll(() async {
    host = await LanHost.start();
    final db = host.db;
    fixture = await HostFixture.seed(db);
    await db.syncDefaultAccounts();
    await (db.update(db.users)..where((u) => u.id.equals(fixture.cashierId)))
        .write(const UsersCompanion(forcePasswordChange: Value(false)));
    await (db.update(db.branches)..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    warehouseId = (await db.select(db.warehouses).get())
        .firstWhere((w) => w.branchId == fixture.branch1).id;
    safeId = (await db.select(db.safes).get())
        .firstWhere((s) => s.safeType == 'cash' && s.isActive).id;
    await (db.update(db.safes)..where((s) => s.id.equals(safeId)))
        .write(SafesCompanion(branchId: Value(fixture.branch1)));
    // S-TAX: this suite is about quantity and states tax 0 on products that
    // carry no rate of their own. A zero line is now accepted only when the
    // effective rate is 0, so the company default is pinned to 0 here (before
    // S-TAX the host also accepted the raw product rate).
    await db.setSetting('pos_default_tax_rate', '0');
    Future<int> product(String code) async {
      final id = await db.insertProduct(ProductsCompanion.insert(
        code: code, name: code, salePrice: const Value(10),
        costPrice: const Value(6), trackInventory: const Value(true)));
      await db.adjustStock(productId: id, warehouseId: warehouseId,
          quantity: 1000, type: 'in', unitCost: 6);
      return id;
    }
    productId = await product('PHONE076');
    cartonProductId = await product('CARTON076');
    for (final unit in [('piece', 1.0), ('carton', 12.0)]) {
      await db.into(db.productUnits).insert(ProductUnitsCompanion.insert(
        productId: cartonProductId, unitName: unit.$1,
        quantityInBase: Value(unit.$2), salePrice: Value(10 * unit.$2),
        isBaseUnit: Value(unit.$2 == 1)));
    }
    expect(await db.userHasPermission(fixture.cashierId, 'pos_price_edit'), isFalse);
    await giveTill(db, fixture.cashierId);
    await db.openShift(fixture.cashierId, 0);
    phone = LanDevice(host.direct, 'phone076', rolesFrom: db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await phone.pair(offer.code, kind: 'pos', branchId: fixture.branch1)).status, 200);
    expect((await phone.login('cashier1', kInitialPw)).status, 200);
    final bootstrap = await phone.get('/api/m1/pos/bootstrap');
    expect(bootstrap.status, 200);
    terminalId = (bootstrap.json['policy'] as Map)['terminalId'] as int;
  });
  tearDownAll(() async { await phone.dispose(); await host.close(); });
  setUp(ApiRateLimiter.reset);

  Future<ApiResp> sell(String route, {required double quantity,
      double price = 10, double factor = 1, int? product, String? unit}) async {
    final n = ++sequence;
    final total = quantity * price;
    // Exact phone wire fields: no cost snapshot and no product unit identity.
    final payload = <String, dynamic>{
      'globalId': 'phone076-$n', 'invoiceNumber': 'B1-T$terminalId-POS-$n',
      'terminalId': terminalId,
      'warehouseId': warehouseId, 'userId': fixture.cashierId,
      'subtotal': total, 'discount': 0, 'tax': 0, 'total': total,
      'paid': total, 'paymentMethod': 'cash', 'cashAmount': total,
      'cashSafeId': safeId,
      'paymentParts': [{'method': 'cash', 'amount': total, 'safeId': safeId}],
      'items': [{'productId': product ?? productId, 'quantity': quantity,
        'quantityInBase': factor, 'unitPrice': price, 'discount': 0,
        'taxRate': 0, 'taxAmount': 0, 'total': total,
        if (unit != null) 'unitName': unit}],
    };
    if (route == 'preview') payload['dryRun'] = true;
    if (route == 'M1' || route == 'preview') {
      return host.direct('POST', '/api/m1/pos/sales', {
        ...phone.headers(), 'x-idempotency-key': 'phone076-$n',
      }, jsonEncode(payload));
    }
    final response = await ApiSalesHandler(host.db, {}).postSale(shelf.Request(
      'POST', Uri.parse('http://localhost/api/sales'), body: jsonEncode(payload),
      headers: {'content-type': 'application/json'},
      context: {ApiUserCtx.userIdKey: fixture.cashierId}));
    return ApiResp(response.statusCode, await response.readAsString());
  }

  Future<void> accepted(ApiResp response, double quantity, double factor) async {
    expect(response.status, 200, reason: '$response');
    final id = response.json['serverId'] as int;
    final line = (await host.db.getSalesInvoiceItems(id)).single;
    expect(line.quantity, quantity);
    expect(line.quantityInBase, factor);
    expect(line.costPrice, 6);
    final cogs = (await host.db.getLeafAccountByPurpose('cogs'))!.id;
    final debit = await host.db.customSelect(
      'SELECT COALESCE(SUM(l.debit-l.credit),0) AS cost '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id '
      "WHERE e.reference_type='sale' AND e.reference_id=$id AND l.account_id=$cogs"
    ).getSingle();
    expect((debit.data['cost'] as num).toDouble(), closeTo(6 * quantity * factor, .001));
  }

  for (final quantity in [1.0, 2.0, 5.0]) {
    test('DEFECT-076 M1 preview legacy quantity=$quantity accepted without writes', () async {
      final count = (await host.db.select(host.db.salesInvoices).get()).length;
      final response = await sell('preview', quantity: quantity, factor: quantity);
      expect(response.status, 200, reason: '$response');
      expect((response.json['items'] as List).single['quantityInBase'], 1);
      expect(response.json['total'], quantity * 10);
      expect((await host.db.select(host.db.salesInvoices).get()).length, count);
    });
  }

  // Boundaries: one/many, current/installed-old phone, real loss, carton/piece.
  for (final route in ['API', 'M1']) {
    for (final quantity in [1.0, 2.0, 5.0]) {
      for (final legacy in [false, true]) {
        test('DEFECT-076 $route catalogue quantity=$quantity legacy=$legacy accepted', () async {
          final before = (await host.db.getProductById(productId))!.currentStock;
          await accepted(await sell(route, quantity: quantity,
              factor: legacy ? quantity : 1), quantity, 1);
          expect((await host.db.getProductById(productId))!.currentStock, before - quantity);
        });
      }
    }
    for (final quantity in [1.0, 5.0]) {
      test('DEFECT-076 $route real below-cost quantity=$quantity rejected atomically', () async {
        final before = (await host.db.getProductById(productId))!.currentStock;
        final count = (await host.db.select(host.db.salesInvoices).get()).length;
        final response = await sell(route, quantity: quantity, price: 5, factor: quantity);
        expect(response.status, 403, reason: '$response');
        expect(response.body, contains('priceBelowCost'));
        expect((await host.db.select(host.db.salesInvoices).get()).length, count);
        expect((await host.db.getProductById(productId))!.currentStock, before);
      });
    }
    test('DEFECT-076 $route cannot understate chosen carton cost with client factor', () async {
      final response = await sell(route, product: cartonProductId, quantity: 5,
        price: 20, factor: 1, unit: 'carton');
      expect(response.status, 403, reason: '$response');
      expect(response.body, contains('priceBelowCost'));
    });
    test('DEFECT-076 $route anonymous valid carton factor is not guessed away', () async {
      await accepted(await sell(route, product: cartonProductId, quantity: 2,
        price: 120, factor: 12), 2, 12);
    });
    test('DEFECT-076 $route unknown client factor never lowers the cost', () async {
      final response = await sell(route, product: cartonProductId, quantity: 1,
        price: 5, factor: 0.01);
      expect(response.status, 403, reason: '$response');
      expect(response.body, contains('priceBelowCost'));
    });
    test('DEFECT-076 $route old shape on a product that has a carton unit', () async {
      await accepted(await sell(route, product: cartonProductId, quantity: 2,
        price: 10, factor: 2), 2, 1);
    });
    test('DEFECT-076 $route carton=12 then pieces use DB factors both ways', () async {
      final before = (await host.db.getProductById(cartonProductId))!.currentStock;
      await accepted(await sell(route, product: cartonProductId, quantity: 2,
        price: 120, factor: 2, unit: 'carton'), 2, 12);
      await accepted(await sell(route, product: cartonProductId, quantity: 5,
        factor: 5, unit: 'piece'), 5, 1);
      expect((await host.db.getProductById(cartonProductId))!.currentStock, before - 29);
    });
  }
}
