// J11: delta pull server -> devices, and conflict handling (server wins).
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/purchases_repository.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';
void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late DevicePos cashier, mgr;
  setUpAll(() async {
    f = await PgFleet.build();
    cashier = DevicePos(f, f.cashier, 'cashier');
    mgr = DevicePos(f, f.manager, 'manager');
    await f.signIn(f.cashier, 'cashier', kCashPw);
    await f.signIn(f.manager, 'manager', kMgrPw);
    await cashier.openShift();
    await eventually(() async => (await f.count('shifts')) > 0);
  });
  tearDownAll(() => f.dispose());

  // Real timestamps (no future stamps): wait a second so the row is strictly newer than the last pull watermark.
  Future<void> serverTouch(String sql) async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await f.serverDb.customStatement(sql);
  }

  test('J11.1 a price changed on the server reaches both devices by delta pull', () async {
    await serverTouch("UPDATE products SET sale_price=77, last_modified_at=(extract(epoch from now()))::bigint, "
        'row_version=row_version+1 WHERE id=${f.productB}');
    for (final d in [f.cashier, f.manager]) {
      await f.deltaPull(d, ['products']);
      final p = (await d.db.getProductById(f.productB))!;
      expect(p.salePrice, 77, reason: '${d.label} sees the new price');
    }
  });

  test('J11.2 a sale rung on the cashier appears on the manager device with the '
      'same number and total', () async {
    final r = await cashier.sell(items: [cashier.lineA(qty: 2)]);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await f.quiesce();
    final srv = (await cashier.serverRowOf(r))!;
    await mgr.on();
    await f.deltaPull(f.manager, ['sales_invoices']);
    final rows = await (f.manager.db.select(f.manager.db.salesInvoices)
          ..where((s) => s.globalId.equals(srv['global_id'] as String)))
        .get();
    expect(rows.length, 1, reason: 'delivered once');
    expect(rows.single.invoiceNumber, srv['invoice_number']);
    expect(rows.single.total, 200);
  });

  test('J11.3a a product RENAMED on the server (no local edit) reaches the device', () async {
    await cashier.on();
    await serverTouch("UPDATE products SET name='اسم جديد', last_modified_at=(extract(epoch from now()))::bigint, row_version=row_version+1 WHERE id=${f.productA}");
    await f.deltaPull(f.cashier, ['products']);
    expect((await f.cashier.db.getProductById(f.productA))!.name, 'اسم جديد');
  });

  test('J11.3 conflict: a local edit and a later server edit of the same product '
      '-> the server version wins on the device', () async {
    await cashier.on();
    await f.cashier.db.customStatement("UPDATE products SET name='محلي', last_modified_at=${DateTime.now().millisecondsSinceEpoch ~/ 1000} WHERE id=${f.productB}");
    // Edit through the server's own DAO (not raw SQL) so any server-side read cache is invalidated.
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    await f.serverDb.updateProduct((await f.serverDb.getProductById(f.productB))!.copyWith(name: 'من الخادم'));
    // ignore: avoid_print
    print('J11.3 local rv/lm=${await f.cashier.db.customSelect('SELECT row_version rv, last_modified_at lm, name FROM products WHERE id=${f.productB}').get().then((r) => r.map((x) => x.data).toList())}');
    // ignore: avoid_print
    print('J11.3 server rv/lm=${await f.rows('SELECT row_version, last_modified_at FROM products WHERE id=${f.productB}')}');
    // ignore: avoid_print
    print('J11.3 local name BEFORE pull=${(await f.cashier.db.getProductById(f.productB))!.name}');
    // ignore: avoid_print
    print('J11.3 server name=${await f.rows('SELECT name FROM products WHERE id=${f.productB}')}');
    await f.deltaPull(f.cashier, ['products']);
    // ignore: avoid_print
    print('J11.3 local name=${(await f.cashier.db.getProductById(f.productB))!.name}');
    final raw = await f.cashier.db.customSelect('SELECT name FROM products WHERE id=${f.productB}').get();
    expect(raw.single.data['name'], 'من الخادم', reason: 'raw SQLite row after the pull');
    expect((await f.cashier.db.getProductById(f.productB))!.name, 'من الخادم',
        reason: 'getProductById (cached read) after the pull');
  });

  test('J11.4 a party created on the server reaches the devices', () async {
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final id = await f.serverDb.insertParty(PartiesCompanion.insert(
        name: 'عميل جديد', isCustomer: const Value(true)));
    await cashier.on();
    await f.deltaPull(f.cashier, ['accounts', 'parties']);
    expect(await f.cashier.db.getPartyById(id), isNotNull);
  });
}
