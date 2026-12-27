// Tables fleet, money: who may collect a table that several devices show, and
// what the main's books hold afterwards (matrix F-01, F-02, F-03, F-07, F-08,
// F-12 in D:\qa\restaurant_net\design.md §5).
//
// Two branch devices over real sockets, and the main's own screen in the same
// process as its server (as in production: one connection for both).
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 30))
library;

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/lan_host_harness.dart' show ApiResp;
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

/// What a device may be told when another one pays the table first.
final _late = {
  TableErrorCode.paymentInProgress.wire,
  TableErrorCode.paymentExceedsDue.wire,
  TableErrorCode.transitionRejected.wire,
};

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('fleet money on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late Till a;
      late Till b;
      late MainTill main;

      /// The first request sent usually wins, so the sides of a race take turns:
      /// the [late] one starts a little after the other, more every round.
      Future<void> headStart(bool late, int round) {
        final step = engine == FleetEngine.postgres ? 20 : 2;
        return Future<void>.delayed(
            Duration(milliseconds: late ? step * (round % 16) : 0));
      }

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        await runAsMain(t);
        a = m.till(t.branchA);
        b = m.till(t.branchB);
        main = MainTill(m);
        debugKitchenTicketPrinter = (_) async {};
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        main.providers.dispose();
        await t.dispose();
      });
      tearDown(() async {
        final broken = await t.invariantViolations();
        for (var i = 0; i < 6; i++) {
          await m.clear(i);
        }
        expect(broken, isEmpty);
      });

      test('F-01 two devices and the main collect one table of 100.000 at once, '
          'x200: one invoice, VAT 13.793, stock once', () async {
        final rounds = fleetRounds(200);
        final wins = {'branch A': 0, 'branch B': 0, 'main': 0};
        final refusals = <String, int>{};
        final start = await m.books();
        for (var round = 0; round < rounds; round++) {
          final order = await a.serve(0, {m.dish: 1});
          final id = (await m.order(order)).id;
          final before = await m.books();

          Future<String> onMain() async {
            // The main needs no network; without a head start for the devices it
            // would win every round.
            await headStart(true, round);
            final outcome = await main.collect(id);
            return outcome.status == TableSettleStatus.success
                ? 'paid'
                : '${outcome.status.name}: ${outcome.message}';
          }

          // The first request sent usually wins: take turns.
          final first = round.isEven ? a : b;
          final second = round.isEven ? b : a;
          final [one, two, three] = await Future.wait([
            first.collect(order, {m.dish: 1}),
            second.collect(order, {m.dish: 1}),
            onMain(),
          ]);
          final answers = round.isEven ? [one, two, three] : [two, one, three];

          expect(answers.where((x) => x == 'paid'), hasLength(1),
              reason: 'round $round: $answers');
          for (final (i, who) in wins.keys.toList().indexed) {
            if (answers[i] == 'paid') {
              wins[who] = wins[who]! + 1;
            } else {
              refusals.update(answers[i].split(':').first, (n) => n + 1,
                  ifAbsent: () => 1);
              if (i < 2) {
                expect(_late, contains(answers[i]), reason: 'round $round');
              } else {
                expect(answers[i], startsWith('rejected'),
                    reason: 'round $round');
              }
            }
          }
          expect((await m.books()).since(before), Books.oneDish,
              reason: 'round $round: $answers');
          expect(await m.tableStatus(0), 'paid', reason: 'round $round');
          expect((await a.run(TableOp.close, {'orderGid': order})).status, 200,
              reason: 'round $round');
        }
        final total = (await m.books()).since(start);
        expect(total['sales'], 100.0 * rounds);
        expect(total['tax'], closeTo(13.793 * rounds, 1e-6));
        expect(total['stock'], -rounds);
        // ignore: avoid_print
        print('F-01 ${engine.name}: wins $wins, refusals $refusals');
      });

      test('F-02 the main collects against one device, x200: one invoice a round',
          () async {
        final rounds = fleetRounds(200);
        final wins = {'branch A': 0, 'main': 0};
        final start = await m.books();
        for (var round = 0; round < rounds; round++) {
          final order = await a.serve(1, {m.dish: 1});
          final id = (await m.order(order)).id;
          final [device, onMain] = await Future.wait([
            a.collect(order, {m.dish: 1}),
            headStart(true, round).then((_) async => (await main.collect(id)).status.name),
          ]);
          expect({device == 'paid', onMain == 'success'}, {true, false},
              reason: 'round $round: $device / $onMain');
          final who = device == 'paid' ? 'branch A' : 'main';
          wins[who] = wins[who]! + 1;
          await m.clear(1);
        }
        final total = (await m.books()).since(start);
        expect((total['invoices'], total['sales'], total['stock']),
            (rounds, 100.0 * rounds, -rounds));
        expect(total['tax'], closeTo(13.793 * rounds, 1e-6));
        // ignore: avoid_print
        print('F-02 ${engine.name}: wins $wins');
      });

      test('F-03 30 cash from A, 50 by card and 20 by click from B, then 1 more: '
          '100.000 in three invoices, the last is refused', () async {
        final order = await a.serve(
            2, {m.plain(1): 2, m.plain(0): 5, m.plain(2): 10},
            taxed: false);
        final before = await m.books();

        Future<void> pay(Till till, Lines lines, String method,
            {double bank = 0, double click = 0}) async {
          final gid = newPaymentGid();
          final body = till.invoice(lines, [gid],
              method: method, bank: bank, click: click);
          final held = await till.hold(order, {gid: body['total']! as double});
          expect(held.status, 200, reason: '$method: $held');
          final sold = await till.sell(body);
          expect(sold.status, 200, reason: '$method: $sold');
        }

        await pay(a, {m.plain(1): 2}, 'cash');
        expect((await m.order(order)).paidAmount, 30);
        expect(await m.tableStatus(2), 'occupied');
        await pay(b, {m.plain(0): 5}, 'card', bank: 50);
        await pay(b, {m.plain(2): 10}, 'click', click: 20);

        final added = (await m.books()).since(before);
        expect((added['invoices'], added['sales'], added['settled']),
            (3, 100, 3));
        expect((await m.order(order)).paidAmount, 100);
        expect(await m.tableStatus(2), 'paid');
        final byTender = {
          for (final i in await (t.host.select(t.host.salesInvoices)
                ..where((i) => i.saleType.equals(kTableSaleType))
                ..orderBy([(i) => OrderingTerm.desc(i.id)])
                ..limit(3))
              .get())
            i.paymentMethod: i.total,
        };
        expect(byTender, {'cash': 30.0, 'card': 50.0, 'click': 20.0});

        final extra = await a.hold(order, {newPaymentGid(): 1});
        expect((extra.status, extra.code),
            (409, TableErrorCode.paymentExceedsDue.wire));
        expect((await m.books()).since(before), added);
      });

      test('F-07 every command sent twice with its key: nothing happens twice',
          () async {
        final prints = <String>[];
        debugKitchenTicketPrinter =
            (job) async => prints.add(job.ticket.workOrderGid);
        addTearDown(() => debugKitchenTicketPrinter = (_) async {});
        final before = await m.books();
        final orders = await m.scalar('SELECT COUNT(*) FROM table_orders');
        final tickets = await m.scalar('SELECT COUNT(*) FROM work_orders');

        Future<Map<String, dynamic>> twice(
            String what, Future<ApiResp> Function(String key) send) async {
          final key = newTableCommandKey();
          final first = await send(key);
          final again = await send(key);
          expect(first.status, 200, reason: '$what: $first');
          expect(again.status, 200, reason: '$what again: $again');
          return again.json;
        }

        final opened = await twice('open', (k) => a.tryOpen(3, key: k));
        final order = TableCommandResult.fromJson(opened).orderGid!;
        await twice('cart',
            (k) => a.cart(order, {m.dish: 1}, kitchen: true, key: k));
        await twice('tax', (k) => a.tax(order, key: k));
        final gid = newPaymentGid();
        await twice('hold', (k) => a.hold(order, {gid: 100}, key: k));
        final sale = a.invoice({m.dish: 1}, [gid]);
        await twice('invoice', (k) => a.sell(sale, key: k));
        // The key's memory may be gone; the invoice's own id still answers.
        final other = await a.sell(sale);
        expect((other.status, other.json['duplicate']), (200, true),
            reason: '$other');
        await twice('close',
            (k) => a.run(TableOp.close, {'orderGid': order}, key: k));

        expect((await m.books()).since(before), Books.oneDish);
        expect(await m.scalar('SELECT COUNT(*) FROM table_orders'), orders + 1);
        expect(await m.scalar('SELECT COUNT(*) FROM work_orders'), tickets + 1);
        expect(prints, hasLength(1));
        final id = (await m.order(order)).id;
        expect(
            await m.scalar('SELECT COUNT(*) FROM table_order_items '
                'WHERE table_order_id = $id'),
            1);
      });

      test('F-08 20.000 added while the main takes 100.000: refused while it '
          'pays, and a table never closes over an unpaid dish', () async {
        final order = await a.serve(4, {m.dish: 1});
        final id = (await m.order(order)).id;
        final before = await m.books();
        final during = <String?>[];
        Future<void> add() async {
          final answer = await a.cart(order, {m.dish: 1, m.side: 1},
              base: {m.dish: 1});
          during.add(answer.status == 200 ? 'added' : answer.code);
        }

        final outcome = await main.collect(id, post: () async {
          await add();
          return main.sell(id);
        });
        await add();

        expect(outcome.status, TableSettleStatus.success,
            reason: '${outcome.message} ${main.saleError}');
        expect(during, [
          TableErrorCode.paymentInProgress.wire,
          TableErrorCode.transitionRejected.wire,
        ]);
        expect((await m.books()).since(before), Books.oneDish);

        // The same, racing: whoever is first, the 20.000 is never lost.
        await m.clear(4);
        final rounds = fleetRounds(60);
        var added = 0;
        for (var round = 0; round < rounds; round++) {
          final gid = await a.serve(4, {m.dish: 1});
          final [cart, paid] = await Future.wait([
            headStart(round.isEven, round)
                .then((_) => a.cart(gid, {m.dish: 1, m.side: 1},
                    base: {m.dish: 1}))
                .then((r) => r.status == 200 ? 'added' : r.code ?? '$r'),
            headStart(round.isOdd, round)
                .then((_) => b.collect(gid, {m.dish: 1})),
          ]);
          final row = await m.order(gid);
          final due = await main.session.amountDue(row.id);
          final close = await b.run(TableOp.close, {'orderGid': gid});
          if (cart == 'added') {
            added++;
            expect(due, paid == 'paid' ? 20 : 120, reason: 'round $round');
            expect(close.status, 409, reason: 'round $round: $close');
          } else {
            expect((paid, due, close.status), ('paid', 0, 200),
                reason: 'round $round: $cart');
          }
          await m.clear(4);
        }
        // ignore: avoid_print
        print('F-08 ${engine.name}: the addition came first in $added of $rounds');
      });

      test('F-12 one device cancels while the other collects, x100: never a '
          'cancelled order with an invoice', () async {
        final rounds = fleetRounds(100);
        var cancelled = 0;
        for (var round = 0; round < rounds; round++) {
          final order = await a.serve(5, {m.dish: 1});
          final before = await m.books();
          final [cancel, paid] = await Future.wait([
            headStart(round.isEven, round)
                .then((_) => a.run(TableOp.cancel, {'orderGid': order}))
                .then((r) => r.status == 200 ? 'cancelled' : r.code ?? '$r'),
            headStart(round.isOdd, round)
                .then((_) => b.collect(order, {m.dish: 1})),
          ]);
          expect({cancel == 'cancelled', paid == 'paid'}, {true, false},
              reason: 'round $round: $cancel / $paid');
          if (cancel == 'cancelled') cancelled++;
          expect((await m.books()).since(before),
              paid == 'paid' ? Books.oneDish : Books.nothing,
              reason: 'round $round');
          expect((await m.order(order)).status,
              paid == 'paid' ? 'open' : 'cancelled',
              reason: 'round $round');
          await m.clear(5);
        }
        // ignore: avoid_print
        print('F-12 ${engine.name}: cancelled $cancelled of $rounds');
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
