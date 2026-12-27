@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  PgFleet.bindEnvironment();
  late PgFleet fleet;
  late LanDevice phone;
  setUpAll(() async {
    HttpOverrides.global = null;
    fleet = await PgFleet.startMain(shim: false);
    await giveTill(fleet.serverDb, fleet.userIds['cashier']!);
    phone = LanDevice(fleet.main.overHttp(fleet.base), 'phone076-http');
    final offer = await fleet.main.issue(kind: 'pos', branchId: fleet.branch1);
    expect((await phone.pair(offer.code, kind: 'pos', branchId: fleet.branch1)).status, 200);
    expect((await phone.login('cashier', kCashPw)).status, 200);
  });
  tearDownAll(() async { await phone.dispose(); await fleet.dispose(); });

  test('DEFECT-076 phone quantity 3 stores cost 6 and posts COGS 18', () async {
    final db = fleet.serverDb;
    final warehouse = (await db.select(db.warehouses).get())
        .firstWhere((w) => w.branchId == fleet.branch1);
    final productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'HTTP-PHONE076', name: 'Phone quantity regression',
      salePrice: const Value(10), costPrice: const Value(6),
      trackInventory: const Value(true)));
    await db.adjustStock(productId: productId, warehouseId: warehouse.id,
        quantity: 100, type: 'in', unitCost: 6);
    final bootstrap = await phone.get('/api/m1/pos/bootstrap');
    expect(bootstrap.status, 200, reason: '$bootstrap');
    final terminal = (bootstrap.json['policy'] as Map)['terminalId'] as int;
    final opened = await phone.transport('POST', '/api/m1/pos/shifts/open', {
      ...phone.headers(), 'x-idempotency-key': 'phone076-http-open',
    }, jsonEncode({'globalId': 'phone076-http-shift', 'openingBalance': 0}));
    expect(opened.status, 201, reason: '$opened');
    final response = await phone.transport('POST', '/api/m1/pos/sales', {
      ...phone.headers(), 'x-idempotency-key': 'phone076-http-sale',
    }, jsonEncode({
      'globalId': 'phone076-http-sale', 'invoiceNumber': 'B1-T$terminal-POS-1',
      'terminalId': terminal, 'shiftGlobalId': 'phone076-http-shift',
      'subtotal': 30, 'discount': 0, 'tax': 0, 'total': 30, 'paid': 30,
      'paymentMethod': 'cash', 'cashAmount': 30, 'cashSafeId': fleet.cashSafeId,
      'paymentParts': [{'method': 'cash', 'amount': 30, 'safeId': fleet.cashSafeId}],
      'items': [{'productId': productId, 'quantity': 3, 'quantityInBase': 1,
        'unitPrice': 10, 'discount': 0, 'taxRate': 0, 'taxAmount': 0, 'total': 30}],
    }));
    expect(response.status, 200, reason: '$response');
    final id = response.json['serverId'] as int;
    final lines = await db.getSalesInvoiceItems(id);
    expect(lines, hasLength(1));
    expect(lines.single.quantity, 3);
    expect(lines.single.quantityInBase, 1);
    expect(lines.single.costPrice, 6);
    expect((await db.getProductById(productId))!.currentStock, 97);
    final cogs = (await db.getLeafAccountByPurpose('cogs'))!.id;
    expect(await fleet.num1('SELECT COALESCE(SUM(l.debit-l.credit),0) '
      'FROM journal_entry_lines l JOIN journal_entries e ON e.id=l.entry_id '
      "WHERE e.reference_type='sale' AND e.reference_id=$id AND l.account_id=$cogs"), 18);
    final entries = await fleet.journalOf(['sale'], id);
    expect(entries, hasLength(1));
    expect(entries.single['d'], entries.single['c']);
  });
}
