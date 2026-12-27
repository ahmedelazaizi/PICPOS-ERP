// Tables fleet under pressure (matrix F-27 in D:\qa\restaurant_net\design.md
// §5): 40 tables, two cashier devices, the phone and the main's own screen all
// opening, adding, moving and collecting at random, for FLEET_PRESSURE_SECONDS
// (300 unless set; the matrix asks for an hour). On a slow PostgreSQL a run under
// a minute may end before any device got as far as a payment, and fails.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 90))
library;

import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/lan_host_harness.dart' show ApiResp;
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

const _tables = 40;
final _seconds =
    int.parse(Platform.environment['FLEET_PRESSURE_SECONDS'] ?? '300');

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    test('F-27 $_tables tables, four tills, ${_seconds}s on ${engine.name}: what '
        'was invoiced is what was paid, and no answer takes over 5 s', () async {
      final t = await TableFleet.start(engine: engine);
      addTearDown(t.dispose);
      final m = await FleetMoney.seed(t, stock: 100000);
      for (var i = t.seed.tableIds.length + 1; i <= _tables; i++) {
        final gid = 'fleet-table-$i';
        t.seed.tableGids.add(gid);
        t.seed.tableIds.add(await t.host.into(t.host.restaurantTables).insert(
            RestaurantTablesCompanion.insert(
                name: 'T$i', globalId: Value(gid))));
      }
      debugKitchenTicketPrinter = (_) async {};
      addTearDown(() => debugKitchenTicketPrinter = null);
      await runAsMain(t);
      final main = MainTill(m);
      addTearDown(main.providers.dispose);

      final menu = {
        for (final d in [m.dish, m.side, for (var i = 0; i < 4; i++) m.plain(i)])
          d.id: d,
      };
      final answers = <String, int>{};
      final unexpected = <String>[];
      void count(String what) =>
          answers.update(what, (n) => n + 1, ifAbsent: () => 1);

      ApiResp note(String what, ApiResp r) {
        count(r.status == 200 ? what : '$what: ${r.code}');
        if (r.status != 200 && r.status != 409) unexpected.add('$what $r');
        return r;
      }

      Lines linesOf(TableOrderView o) =>
          {for (final i in o.items) menu[i.productId]!: i.quantity};

      Future<TableLiveSnapshot> live(Till till) async =>
          TableLiveSnapshot.fromJson(
              note('live', await till.run(TableOp.live, const {})).json);

      final end = DateTime.now().add(Duration(seconds: _seconds));
      Till.slowest = Duration.zero;

      Future<void> device(Till till, int seed, {required bool collects}) async {
        final dice = Random(seed);
        while (DateTime.now().isBefore(end)) {
          final floor = await live(till);
          final table = dice.nextInt(_tables);
          final gid = t.seed.tableGids[table];
          final order = floor.orders.where((o) => o.tableGid == gid).firstOrNull;
          if (order == null) {
            note('open', await till.tryOpen(table));
            continue;
          }
          final roll = dice.nextInt(10);
          if (order.items.isEmpty || roll < 4) {
            final base = linesOf(order);
            final dish = menu.values.elementAt(dice.nextInt(menu.length));
            note(
                'cart',
                await till.cart(order.gid,
                    {...base, dish: (base[dish] ?? 0) + 1},
                    base: base, kitchen: dice.nextBool()));
          } else if (!collects) {
            note('bill',
                await till.run(TableOp.billRequest, {'orderGid': order.gid}));
          } else if (roll == 4) {
            note(
                'move',
                await till.run(TableOp.transfer, {'orderGid': order.gid}, body: {
                  'toTableGid': t.seed.tableGids[dice.nextInt(_tables)],
                }));
          } else if (order.paidAmount > 0) {
            note('close', await till.run(TableOp.close, {'orderGid': order.gid}));
          } else if (!order.taxEnabled) {
            note('tax', await till.tax(order.gid));
          } else {
            final result = await till.collect(order.gid, linesOf(order));
            count('collect: $result');
            if (result != 'paid' &&
                TableErrorCode.fromWire(result)?.status != 409) {
              unexpected.add('collect $result');
            }
          }
        }
      }

      Future<void> onMain() async {
        final dice = Random(99);
        while (DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          final table = t.seed.tableIds[dice.nextInt(_tables)];
          final order = await t.host.getActiveOrderForTable(table);
          if (order == null || !order.taxEnabled) continue;
          try {
            if (order.paidAmount > 0) {
              await main.session
                  .closeTable(tableId: table, userId: 1, userName: 'main');
              count('main close');
            } else if (await main.session.amountDue(order.id) > 0) {
              count('main collect: ${(await main.collect(order.id)).status.name}');
            }
          } on TableTransitionException {
            count('main: refused');
          }
        }
      }

      await Future.wait([
        device(m.till(t.branchA), 1, collects: true),
        device(m.till(t.branchB), 2, collects: true),
        device(m.till(t.phone), 3, collects: false),
        onMain(),
      ]);

      // ignore: avoid_print
      print('F-27 ${engine.name}: slowest ${Till.slowest.inMilliseconds} ms, '
          '$answers');
      expect(unexpected, isEmpty);
      expect(answers['collect: paid'], greaterThan(0));
      expect(await t.invariantViolations(), isEmpty);
      final books = (await m.books()).values;
      expect(
          books['invoices'],
          await m.scalar("SELECT COUNT(*) FROM table_order_payments "
              "WHERE status = 'settled'"));
      expect(
          books['sales'],
          closeTo(
              await m.scalar('SELECT SUM(amount) FROM table_order_payments '
                  "WHERE status = 'settled'"),
              1e-6));
      expect(books['entries'], books['invoices']);
      expect(books['vat'], closeTo(books['tax']!, 1e-6));
      expect(
          await m.scalar('SELECT COALESCE(SUM(i.quantity), 0) '
              'FROM sales_invoice_items i JOIN sales_invoices s '
              "ON s.id = i.invoice_id WHERE s.sale_type = 'table' "
              'AND i.product_id = ${m.dish.id}'),
          100000 - books['stock']!);
      expect(Till.slowest, lessThan(const Duration(seconds: 5)));
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
