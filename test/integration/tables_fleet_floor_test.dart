// Tables fleet, the floor and the kitchen: two devices and the phone act on the
// same tables (matrix F-11, F-14, F-15, F-16, F-17, F-19, F-20, F-21, F-24 in
// D:\qa\restaurant_net\design.md §5), over real sockets.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 30))
library;

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database_barrel.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../helpers/lan_host_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('fleet floor on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late Till a;
      late Till b;
      late Till phone;
      final printed = <KitchenTicketPrintJob>[];

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        await runAsMain(t);
        a = m.till(t.branchA);
        b = m.till(t.branchB);
        phone = m.till(t.phone);
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        await t.dispose();
      });
      setUp(() {
        printed.clear();
        debugKitchenTicketPrinter = (job) async => printed.add(job);
      });
      tearDown(() async {
        expect(t.faults.armed, 0, reason: 'a fault never fired');
        final broken = await t.invariantViolations();
        for (var i = 0; i < 6; i++) {
          await m.clear(i);
        }
        expect(broken, isEmpty);
      });

      Future<TableOrderView> seen(Till till, String order) async =>
          TableLiveSnapshot.fromJson((await till.run(TableOp.live, const {})).json)
              .orders
              .singleWhere((o) => o.gid == order);

      Future<List<WorkOrder>> tickets() => (t.host.select(t.host.workOrders)
            ..orderBy([(w) => OrderingTerm.asc(w.id)]))
          .get();

      test('F-14 two devices open one table at once, x200: one live order',
          () async {
        final wins = [0, 0];
        for (var round = 0; round < fleetRounds(200); round++) {
          final turn = round.isEven ? [a, b] : [b, a];
          final answers =
              await Future.wait([for (final till in turn) till.tryOpen(0)]);
          expect([for (final r in answers) r.status]..sort(), [200, 409],
              reason: 'round $round: $answers');
          final winner = turn[answers.indexWhere((r) => r.status == 200)];
          wins[winner == a ? 0 : 1]++;
          expect(await m.liveOn(0), hasLength(1), reason: 'round $round');
          await m.clear(0);
        }
        // ignore: avoid_print
        print('F-14 ${engine.name}: wins $wins');
      });

      test('F-11 A merges 3 into 4 while B moves 4 to 6, x100: no dish is lost, '
          'no table holds two orders, nothing hangs', () async {
        final outcomes = <String, int>{};
        for (var round = 0; round < fleetRounds(100); round++) {
          final three = await a.serve(2, {m.plain(0): 1}, taxed: false);
          final four = await b.serve(3, {m.plain(1): 1}, taxed: false);

          final answers = await Future.wait([
            a.run(TableOp.merge, {'orderGid': three},
                body: {'targetOrderGid': four}),
            b.run(TableOp.transfer, {'orderGid': four},
                body: {'toTableGid': t.seed.tableGids[5]}),
          ]);

          for (final r in answers) {
            expect(r.status, anyOf(200, 409), reason: 'round $round: $r');
          }
          expect(answers.any((r) => r.status == 200), isTrue,
              reason: 'round $round: $answers');
          outcomes.update(
              answers.map((r) => r.status == 200 ? 'done' : r.code).join(' / '),
              (n) => n + 1,
              ifAbsent: () => 1);
          final live = [
            for (final table in [2, 3, 5]) await m.liveOn(table),
          ];
          expect(live.every((orders) => orders.length < 2), isTrue,
              reason: 'round $round: $answers');
          final dishes = <int, double>{};
          for (final o in live.expand((x) => x)) {
            for (final i in await t.host.getTableOrderItems(o.id)) {
              dishes.update(i.productId, (q) => q + i.quantity,
                  ifAbsent: () => i.quantity);
            }
          }
          expect(dishes, {m.plain(0).id: 1, m.plain(1).id: 1},
              reason: 'round $round: $answers');
          for (final table in [2, 3, 5]) {
            await m.clear(table);
          }
        }
        // ignore: avoid_print
        print('F-11 ${engine.name}: merge / move $outcomes');
      });

      test('two devices take dishes off one table to two others at once, x50: '
          'what moved plus what stayed is what was ordered', () async {
        for (var round = 0; round < fleetRounds(50); round++) {
          final order = await a.serve(0, {m.dish: 3}, taxed: true);
          final item = (await seen(a, order)).items.single.gid;
          Future<ApiResp> take(Till till, int to) => till.run(
                  TableOp.transfer, {'orderGid': order}, body: {
                'toTableGid': t.seed.tableGids[to],
                'items': [
                  {'itemGid': item, 'quantity': 2},
                ],
              });
          final answers = await Future.wait([take(a, 1), take(b, 2)]);

          expect([for (final r in answers) r.status]..sort(), [200, 409],
              reason: 'round $round: only 3 were ordered: $answers');
          var units = 0.0;
          for (final table in [0, 1, 2]) {
            for (final o in await m.liveOn(table)) {
              for (final i in await t.host.getTableOrderItems(o.id)) {
                units += i.quantity;
              }
            }
          }
          expect(units, 3, reason: 'round $round');
          for (final table in [0, 1, 2]) {
            await m.clear(table);
          }
        }
      });

      test('F-15 four dishes of two sections, then one more: two tickets, then '
          'one with the addition alone', () async {
        final order = await a.open(0);
        final four = {for (var i = 0; i < 4; i++) m.plain(i): 1.0};
        final first = TableCartResult.fromJson(
            (await a.cart(order, four, kitchen: true)).json);
        expect(first.tickets.map((x) => x.station).toSet(), hasLength(2));
        expect(first.allPrinted, isTrue);
        expect([for (final job in printed) job.lines.length], [2, 2]);

        printed.clear();
        final more = await a.cart(order, {...four, m.plain(0): 2},
            base: four, kitchen: true);
        expect(more.status, 200, reason: '$more');
        final line = printed.single.lines.single;
        expect((line.name, line.quantity), (m.plain(0).gid, 1));
      });

      test('F-16 the kitchen printer is off: the device is told, the ticket '
          'stands, and a reprint prints it', () async {
        debugKitchenTicketPrinter =
            (_) async => throw StateError('printer is off');
        final order = await a.open(0);
        final sent = TableCartResult.fromJson(
            (await a.cart(order, {m.dish: 1}, kitchen: true)).json);
        final ticket = sent.tickets.single;
        expect((ticket.printed, sent.allPrinted), (false, false));
        expect(ticket.printError, isNotEmpty);
        expect(ticket.printError, isNot(contains('StateError')));
        expect((await tickets()).last.globalId, ticket.workOrderGid);

        debugKitchenTicketPrinter = (job) async => printed.add(job);
        final again = await a
            .run(TableOp.reprint, {'workOrderGid': ticket.workOrderGid});
        expect(KitchenTicketResult.fromJson(again.json).printed, isTrue);
        expect(printed.single.ticket.workOrderGid, ticket.workOrderGid);
      });

      test('F-17 the reply to a kitchen order is lost and it is sent again: one '
          'ticket, one print', () async {
        final order = await a.open(0);
        final before = (await tickets()).length;
        final key = newTableCommandKey();
        t.faults.dropResponse('POST', RegExp(r'/cart$'),
            deviceId: t.branchA.device.id);
        await expectLater(a.cart(order, {m.dish: 1}, kitchen: true, key: key),
            throwsA(isA<http.ClientException>()));

        final again = await a.cart(order, {m.dish: 1}, kitchen: true, key: key);
        expect(again.status, 200, reason: '$again');
        expect(await tickets(), hasLength(before + 1));
        expect(printed, hasLength(1));
      });

      test('F-19 the phone opens and orders two dishes, a cashier device '
          'collects 102.000 at the main\'s prices', () async {
        final order = await phone.open(0);
        final cheap = Dish(m.dish.id, m.dish.gid, 0.5); // a tampered price
        final sent = await phone.cart(order, {cheap: 1, m.plain(2): 1},
            kitchen: true);
        expect(sent.status, 200, reason: '$sent');
        expect(printed, hasLength(2), reason: 'one sheet a section, on the main');

        final onA = await seen(a, order);
        expect([for (final i in onA.items) i.unitPrice], [86.207, 2]);
        expect((await a.tax(order)).status, 200);
        expect((await seen(phone, order)).total, 102);

        final before = await m.books();
        expect(await a.collect(order, {m.dish: 1, m.plain(2): 1}), 'paid');
        final added = (await m.books()).since(before);
        expect(
            (added['invoices'], added['sales'], added['tax'], added['stock']),
            (1, 102, 13.793, -1));
        expect((await seen(phone, order)).paidAmount, 102);
      });

      test('F-20 the phone loses the main: nothing reaches it, and the same '
          'order sent on return is taken once', () async {
        final order = await phone.open(0);
        final key = newTableCommandKey();
        t.faults.dropRequest('POST', RegExp(r'/cart$'));
        await expectLater(phone.cart(order, {m.dish: 1}, key: key),
            throwsA(isA<http.ClientException>()));
        expect((await seen(phone, order)).items, isEmpty);

        for (var i = 0; i < 2; i++) {
          final sent = await phone.cart(order, {m.dish: 1}, key: key);
          expect(sent.status, 200, reason: '$sent');
        }
        expect((await seen(phone, order)).items.single.quantity, 1);
      });

      test('F-21 the phone\'s user may not add items: 403 in Arabic, and nothing '
          'is written', () async {
        final order = await phone.open(0);
        final role =
            (await t.host.getAllRoles()).firstWhere((r) => r.name == 'كاشير');
        final held = await t.host.getPermissionsForRole(role.id);
        await t.host.setRolePermissions(role.id, [
          for (final p in held)
            if (p.code != PermissionCodes.tablesAddItems) p.id,
        ]);
        addTearDown(() =>
            t.host.setRolePermissions(role.id, [for (final p in held) p.id]));

        final refused = await phone.cart(order, {m.dish: 1});

        expect(refused.status, 403, reason: '$refused');
        final shown =
            TableApiException.fromResponse(refused.status, refused.body);
        expect(shown.code, TableErrorCode.permissionDenied);
        expect(shown.message, matches(RegExp('[\u0600-\u06FF]')));
        expect((await seen(phone, order)).items, isEmpty);
      });

      test('F-24 a warehouse device reaches no table or kitchen route', () async {
        final store = LanDevice(t.fleet.main.overHttp(t.fleet.base),
            'fleet-warehouse-${engine.name}');
        final offer = await t.fleet.main.issue(
            kind: 'warehouse',
            branchId: t.fleet.branch1,
            fingerprint: 'ab' * 32);
        final paired = await store.pair(offer.code,
            kind: 'warehouse', branchId: t.fleet.branch1);
        expect(paired.status, 200, reason: '$paired');
        expect((await store.login('cashier', kCashPw)).status, 200);
        final till = m.till(FleetActor(store, t.fleet.base, 'cashier'));
        for (final op in TableOp.values) {
          final params = {
            for (final p in RegExp(r'<(\w+)>').allMatches(op.pattern)) p[1]!: 'x',
          };
          final answer = await till.run(op, params);
          expect(answer.status, 403, reason: '${op.name}: $answer');
          expect(answer.body, contains('device_scope'), reason: op.name);
        }
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
