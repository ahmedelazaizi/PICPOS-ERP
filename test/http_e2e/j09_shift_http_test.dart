// J9: shift open/close from a device; the server computes the expected scope.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:io' show HttpOverrides;

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';

import 'http_dsl.dart';
import 'pg_fleet.dart';
void main() {
  PgFleet.bindEnvironment();
  setUpAll(() => HttpOverrides.global = null);
  late PgFleet f;
  late DevicePos cashier;
  setUpAll(() async {
    f = await PgFleet.build();
    cashier = DevicePos(f, f.cashier, 'cashier');
    await f.signIn(f.cashier, 'cashier', kCashPw);
  });
  tearDownAll(() => f.dispose());

  test('J9.1 open with 100, 3 cash sales (300) + a card-less mixed day, close '
      'with the counted cash: server expected == opening + cash sales', () async {
    await cashier.openShift(opening: 100);
    expect(await eventually(() async => (await f.count('shifts', 'user_id=${cashier.userId}')) == 1), isTrue);
    final open = (await f.rows('SELECT * FROM shifts WHERE user_id=${cashier.userId}')).single;
    expect(open['status'], 'open');
    expect((open['opening_balance'] as num).toDouble(), closeTo(100, 0.001));
    for (var i = 0; i < 3; i++) {
      final r = await cashier.sell();
      expect(r.isSuccess, isTrue, reason: failureOf(r));
    }
    await f.quiesce();
    final cashSales = await f.num1(
        'SELECT coalesce(sum(cash_paid),0) FROM sales_invoices WHERE user_id=${cashier.userId} AND NOT is_deleted');
    expect(cashSales, closeTo(300, 0.001));

    await cashier.on();
    final ok = await ClientWriteInterceptor.closeShift(userId: cashier.userId, actualCash: 400);
    expect(ok, isTrue);
    await f.quiesce();
    final closed = (await f.rows('SELECT * FROM shifts WHERE user_id=${cashier.userId}')).single;
    expect(closed['status'], 'closed', reason: 'closed on the server');
    expect((closed['actual_cash'] as num).toDouble(), closeTo(400, 0.001));
    expect((closed['expected_cash'] as num).toDouble(), closeTo(400, 0.001),
        reason: 'expected scope = opening 100 + this shift cash 300');
    expect((closed['variance'] as num).toDouble(), closeTo(0, 0.001));
    expect(closed['end_time'], isNotNull);
    expect(await cashier.outbox(), isEmpty);
    await f.checkInvariants(ctx: 'J9.1');
  });

  test('J9.2 a second shift counted SHORT 20 records the variance on the server', () async {
    await cashier.openShift(opening: 0);
    await eventually(() async => (await f.count('shifts', "user_id=${cashier.userId} AND status='open'")) == 1);
    final r = await cashier.sell(items: [cashier.lineB(qty: 2)]);
    expect(r.isSuccess, isTrue, reason: failureOf(r));
    await f.quiesce();
    await cashier.on();
    expect(await ClientWriteInterceptor.closeShift(userId: cashier.userId, actualCash: 80), isTrue);
    await f.quiesce();
    final last = (await f.rows("SELECT * FROM shifts WHERE user_id=${cashier.userId} ORDER BY id DESC LIMIT 1")).single;
    expect(last['status'], 'closed');
    expect((last['expected_cash'] as num).toDouble(), closeTo(100, 0.001));
    expect((last['variance'] as num).toDouble(), closeTo(-20, 0.001));
  });
}
