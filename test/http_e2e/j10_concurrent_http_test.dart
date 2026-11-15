// J10: numbering across two devices + 20x2 concurrent sales on PG.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 20))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;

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
    await cashier.openShift();
    await f.signIn(f.manager, 'manager', kMgrPw);
    await mgr.openShift();
    await eventually(() async => (await f.count('shifts')) == 2);
  });
  tearDownAll(() => f.dispose());

  test('J10.1 two devices of the same branch each ring one sale: the number '
      'PRINTED on each receipt is the number STORED on the server', () async {
    final a = await cashier.sell();
    final b = await mgr.sell();
    expect(a.isSuccess && b.isSuccess, isTrue);
    await f.quiesce();
    // ignore: avoid_print
    print('J10.1 server invoices: ${await f.rows('SELECT id,invoice_number,user_id,global_id FROM sales_invoices ORDER BY id')} outboxC=${(await cashier.outbox()).length} outboxM=${(await mgr.outbox()).length}');
    for (final (pos, r) in [(cashier, a), (mgr, b)]) {
      final printed = await pos.localNumber(r);
      final stored = (await pos.serverRowOf(r))!['invoice_number'];
      expect(stored, printed,
          reason: '${pos.username}: receipt shows "$printed" but the server stored "$stored"');
    }
  });

  test('J10.3 BOTH devices offline ring one sale each (same local counter value): '
      'after the replay the printed number == the stored number on each', () async {
    await f.startWorker(f.cashier);
    await f.mainDown();
    await cashier.on();
    final a = await cashier.sell();
    await mgr.on();
    final b = await mgr.sell();
    expect(a.isSuccess && b.isSuccess, isTrue);
    final pa = await cashier.localNumber(a);
    final pb = await mgr.localNumber(b);
    await f.mainUp();
    await cashier.on();
    await f.drain(f.cashier);
    await mgr.on();
    await f.startWorker(f.manager);
    await f.drain(f.manager);
    await f.quiesce();
    final sa = (await cashier.serverRowOf(a))!['invoice_number'];
    final sb = (await mgr.serverRowOf(b))!['invoice_number'];
    // ignore: avoid_print
    print('J10.3 printed=[$pa,$pb] stored=[$sa,$sb]');
    expect(pa, matches(RegExp(r'^B1-T\d+-POS-\d+$')));
    expect(pb, matches(RegExp(r'^B1-T\d+-POS-\d+$')));
    expect(pa, isNot(pb), reason: 'each registered terminal has its own series');
    expect(sa, pa, reason: 'cashier receipt $pa vs stored $sa');
    expect(sb, pb, reason: 'manager receipt $pb vs stored $sb');
  });

  Map<String, dynamic> payload(String user, int i, int seq) => {
        'globalId': 'gid-$user-$seq-$i-${DateTime.now().microsecondsSinceEpoch}',
        'invoiceNumber': 'B1-POS-${100 + i}',
        'clientIpSuffix': 'CL',
        'warehouseId': f.warehouseId,
        'userId': f.userIds[user],
        'createdByUsername': user,
        'branchId': f.branch1,
        'subtotal': 100.0, 'discount': 0.0, 'tax': 0.0, 'total': 100.0, 'paid': 100.0,
        'roundingAdjustment': 0.0, 'paymentMethod': 'cash', 'deliveryFee': 0.0,
        'cashAmount': 100.0, 'bankAmount': 0.0, 'saleType': 'default',
        'items': [
          {
            'productId': f.productA, 'productGlobalId': f.productAGid,
            'quantity': 1.0, 'unitPrice': 100.0, 'discount': 0.0,
            'taxRate': 0.0, 'taxAmount': 0.0, 'total': 100.0,
            'costPrice': 60.0, 'quantityInBase': 1.0,
          }
        ],
        'invoiceDate': DateTime.now().toIso8601String(),
        'cashSafeId': f.cashSafeId,
      };

  test('J10.2 20 sales from each of two devices run concurrently (same number '
      'series on purpose): unique numbers, no deadlock, totals match', () async {
    ApiRateLimiter.reset();
    final pa = await f.peer(f.cashier);
    final pb = await f.peer(f.manager);
    expect((await pa.login('cashier', kCashPw)).status, 200);
    expect((await pb.login('manager', kMgrPw)).status, 200);
    final dl0 = await f.num1('SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()');
    final inv0 = await f.count('sales_invoices');
    final stock0 = await f.stockOf(f.productA);
    final sum0 = await f.num1('SELECT coalesce(sum(total),0) FROM sales_invoices WHERE NOT is_deleted');

    Future<List<int>> run(LanDevice p, String user) async {
      final out = <int>[];
      for (var i = 0; i < 20; i++) {
        final r = await p.post('/api/sales', payload(user, i, 1));
        out.add(r.status);
        if (r.status >= 400) {
          // ignore: avoid_print
          print('J10.2 $user #$i -> ${r.status} ${r.body}');
        }
      }
      return out;
    }

    final sw = Stopwatch()..start();
    final res = await Future.wait([run(pa, 'cashier'), run(pb, 'manager')])
        .timeout(const Duration(minutes: 8));
    // ignore: avoid_print
    print('J10.2 40 concurrent sales took ${sw.elapsedMilliseconds} ms');
    final all = res.expand((e) => e).toList();
    expect(all.where((s) => s == 200 || s == 201).length, 40, reason: 'statuses: $all');
    expect(await f.count('sales_invoices'), inv0 + 40);
    final dups = await f.rows('SELECT invoice_number, count(*) FROM sales_invoices WHERE NOT is_deleted '
        'GROUP BY invoice_number HAVING count(*)>1');
    expect(dups, isEmpty, reason: 'document numbers are unique: $dups');
    expect(await f.stockOf(f.productA), closeTo(stock0 - 40, 0.001));
    expect(await f.num1('SELECT coalesce(sum(total),0) FROM sales_invoices WHERE NOT is_deleted'),
        closeTo(sum0 + 4000, 0.01));
    expect(await f.num1('SELECT deadlocks FROM pg_stat_database WHERE datname=current_database()'), dl0,
        reason: 'no PostgreSQL deadlock');
    await f.checkInvariants(ctx: 'J10.2');
  });
}
