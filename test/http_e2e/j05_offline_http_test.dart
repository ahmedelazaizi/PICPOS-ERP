// J5: offline outbox -> restart -> drain once (idempotency) -> duplicate retry
// still once -> a definitive 4xx during replay dead-letters with the reason.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/server_proxy.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';

void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late DevicePos cashier;
  setUp(() async {
    f = await PgFleet.build();
    cashier = DevicePos(f, f.cashier, 'cashier');
    await f.signIn(f.cashier, 'cashier', kCashPw);
    await cashier.openShift();
    await eventually(() async => (await f.count('shifts')) > 0);
    await f.startWorker(f.cashier);
  });
  tearDown(() => f.dispose());

  test('J5.1 server down: sale is queued; restart on the same port; drain -> '
      'stored ONCE; duplicate replay -> still once', () async {
    await f.mainDown();
    await f.signIn(f.cashier, 'cashier', kCashPw); // offline login (stamp)
    final inv0 = await f.count('sales_invoices');
    final stock0 = await f.stockOf(f.productA);
    final r = await cashier.sell(items: [cashier.lineA(qty: 2)]);
    expect(r.isSuccess, isTrue, reason: 'offline-first: the cashier still sells: ${failureOf(r)}');
    await eventually(() async => (await cashier.outbox()).isNotEmpty);
    final out = await cashier.outbox();
    // ignore: avoid_print
    print('J5 outbox: ${out.map((o) => '${o.targetTable}/${o.operation}/${o.status}/${o.lastError}').toList()}');
    expect(out.where((o) => o.status == 'pending').length, 1, reason: 'queued');
    expect(out.single.idempotencyKey, isNotNull);
    expect(await f.count('sales_invoices'), inv0, reason: 'nothing reached the server');
    final printed = await cashier.localNumber(r);
    final gid = (jsonDecode(out.single.payload) as Map)['globalId'] as String;

    await f.mainUp();
    await f.drain(f.cashier);
    expect(await f.count('sales_invoices', "global_id='$gid'"), 1, reason: 'stored once');
    expect(await f.stockOf(f.productA), closeTo(stock0 - 2, 0.001));
    expect((await f.rows("SELECT id FROM sales_invoices WHERE global_id='$gid'")).length, 1);
    final id = (await f.rows("SELECT id FROM sales_invoices WHERE global_id='$gid'")).single['id'] as int;
    expect((await f.journalOf(['sale', 'sales_invoice'], id)).length, 1);
    expect((await cashier.outbox()).where((o) => o.status == 'pending'), isEmpty,
        reason: 'queue drained');
    final stored = (await f.rows("SELECT invoice_number FROM sales_invoices WHERE id=$id")).single['invoice_number'];
    expect(stored, printed, reason: 'printed == stored after replay');

    // duplicate delivery (lost ack): same payload + SAME idempotency key
    await f.signIn(f.cashier, 'cashier', kCashPw);
    await f.use(f.cashier);
    final payload = jsonDecode(out.single.payload) as Map<String, dynamic>;
    await ServerProxy.instance.submitSale(payload, idempotencyKey: out.single.idempotencyKey);
    // and a second replay by the worker of the very same row
    await f.cashier.db.customStatement("UPDATE sync_outbox SET status='pending', attempts=0");
    await f.drain(f.cashier);
    expect(await f.count('sales_invoices', "global_id='$gid'"), 1, reason: 'still once');
    expect(await f.stockOf(f.productA), closeTo(stock0 - 2, 0.001), reason: 'stock decreased once');
    expect((await f.journalOf(['sale', 'sales_invoice'], id)).length, 1);
    await f.checkInvariants(ctx: 'J5.1');
  });

  test('J5.2 queued sale refused by the server on replay (403) -> dead-letter '
      'with the server reason, never stored', () async {
    await f.mainDown();
    await f.signIn(f.cashier, 'cashier', kCashPw);
    final inv0 = await f.count('sales_invoices');
    // The local gate would refuse a credit sale for the cashier: bypass it the
    // way an operator with a stale local role would (role changed on the server).
    final r = await cashier.sell(method: 'credit', total: 100, preVerified: true);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await eventually(() async => (await cashier.outbox()).isNotEmpty);
    expect((await cashier.outbox()).where((o) => o.status == 'pending').length, 1);
    await f.mainUp();
    await f.drain(f.cashier);
    final rows = await cashier.outbox();
    expect(rows.single.status, 'dead_letter');
    expect(rows.single.lastError, contains('permission_denied:pos_payment_credit'));
    expect(await f.count('sales_invoices'), inv0, reason: 'nothing stored');
  });
}

