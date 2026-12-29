// What the head of a table order holds (session number, guests, customer, why it
// was cancelled), moving and merging an order that is partly paid, and table
// bookings: a main and two branch devices over a real socket, on SQLite and
// PostgreSQL. The same rules on a device's own screens and services are in
// `table_desk_extras_test.dart`.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
//
// Requests are spelled out as a device sends them, so a change of the wire
// shows here.
@Timeout(Duration(minutes: 12))
library;

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/lan_host_harness.dart' show ApiResp;
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('table header and bookings on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late Till a, b;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        a = m.till(t.branchA);
        b = m.till(t.branchB);
        for (final role in await t.host.getAllRoles()) {
          if (role.name != 'كاشير' && role.name != 'محاسب') continue;
          final all = await t.host.getAllPermissions();
          final held = await t.host.getPermissionsForRole(role.id);
          await t.host.setRolePermissions(role.id, {
            for (final p in held) p.id,
            for (final p in all)
              if (p.code == 'pos_customer_select') p.id,
          }.toList());
        }
      });
      tearDownAll(() async {
        await fleetIdle(t);
        await t.dispose();
      });
      setUp(() async {
        ApiRateLimiter.reset();
        await runAsMain(t);
        for (var i = 0; i < t.seed.tableIds.length; i++) {
          await m.clear(i);
        }
        await t.host.customStatement('DELETE FROM table_bookings');
      });

      Future<Map<String, Object?>> row(String table, String gid) async =>
          (await t.host
                  .customSelect("SELECT * FROM $table WHERE global_id = '$gid'")
                  .getSingle())
              .data;
      Future<int> count(String sql) async =>
          (await m.scalar('SELECT COUNT(*) FROM $sql')).toInt();
      Future<String?> sessionNo(String order) async =>
          (await row('table_orders', order))['session_no'] as String?;

      Future<ApiResp> onOrder(Till till, String order, String verb,
              Map<String, Object?> body) =>
          till.post('/api/tables/orders/$order/$verb', body);
      Future<ApiResp> book(Till till, int table, DateTime start,
              {int minutes = 90,
              String name = 'أحمد',
              Map<String, Object?> more = const {}}) =>
          till.post('/api/tables/${t.seed.tableGids[table]}/bookings', {
            'guestName': name,
            'phone': '0790001122',
            'guestCount': 4,
            'startsAt': start.toUtc().toIso8601String(),
            'durationMin': minutes,
            ...more,
          });
      Future<ApiResp> onBooking(Till till, String booking, String verb,
              [Map<String, Object?> body = const {}]) =>
          till.post('/api/tables/bookings/$booking/$verb', body);
      Future<List<Map<String, Object?>>> bookings() async => [
            for (final r in await t.host
                .customSelect('SELECT * FROM table_bookings ORDER BY id')
                .get())
              r.data,
          ];
      Future<String> shownStatus(int table) async {
        final live = await a.run(TableOp.live, const {});
        expect(live.status, 200, reason: '$live');
        return TableLiveSnapshot.fromJson(live.json)
            .tables
            .firstWhere((v) => v.gid == t.seed.tableGids[table])
            .status;
      }

      void ok(ApiResp r) => expect(r.status, 200, reason: '$r');

      // ── the session ─────────────────────────────────────────────────────

      test('two sessions in a row on one table have two numbers, and neither '
          'comes back', () async {
        final first = await a.open(0);
        final one = await sessionNo(first);
        ok(await a.run(TableOp.cancel, {'orderGid': first}));
        final second = await b.open(0);
        final two = await sessionNo(second);
        ok(await b.run(TableOp.cancel, {'orderGid': second}));
        final three = await sessionNo(await a.open(0));

        expect([one, two, three], everyElement(isNotEmpty));
        expect({one, two, three}, hasLength(3));
        expect(await sessionNo(first), one);
      });

      test('every way to open an order numbers it: two devices at once, the '
          "main's own screen, and items moved to a free table", () async {
        final both = await Future.wait([a.open(0), b.open(1)]);
        final own = await t.host.createTableOrder(t.seed.tableIds[2]);
        final from = await a.serve(3, {m.plain(0): 2}, taxed: false);
        final live = await t.host.getTableOrderItems((await m.order(from)).id);
        ok(await a.run(TableOp.transfer, {'orderGid': from}, body: {
          'toTableGid': t.seed.tableGids[4],
          'items': [
            {'itemGid': live.single.globalId, 'quantity': 1},
          ],
        }));

        final numbers = [
          for (final gid in both) await sessionNo(gid),
          (await t.host.customSelect(
                  'SELECT session_no FROM table_orders WHERE id = $own')
                  .getSingle())
              .data['session_no'],
          await sessionNo(from),
          await sessionNo((await m.liveOn(4)).single.globalId!),
        ];
        expect(numbers, everyElement(isNotNull));
        expect(numbers.toSet(), hasLength(5));
      });

      test('the guest count is changed on the main, above the capacity too, '
          'and never below one', () async {
        final order = await a.open(0);

        ok(await onOrder(a, order, 'guests', {'guestCount': 6}));
        expect((await row('table_orders', order))['guest_count'], 6);
        final none = await onOrder(b, order, 'guests', {'guestCount': 0});
        expect(none.status, inInclusiveRange(400, 422), reason: '$none');
        expect((await row('table_orders', order))['guest_count'], 6);

        ok(await a.run(TableOp.cancel, {'orderGid': order}));
        final closed = await onOrder(a, order, 'guests', {'guestCount': 2});
        expect(closed.status, 409, reason: '$closed');
        expect(
            await count("activity_logs WHERE action = 'table_guests' "
                "AND entity_id = ${t.seed.tableIds[0]}"),
            1);
      });

      test('a customer by name is kept on the order and creates no party; a '
          'registered one replaces it', () async {
        final order = await a.open(0);
        final parties = await count('parties');

        ok(await onOrder(a, order, 'customer', {'customerName': ' أبو سامي '}));
        var saved = await row('table_orders', order);
        expect(saved['customer_name'], 'أبو سامي');
        expect(saved['customer_id'], isNull);
        expect(await count('parties'), parties);

        final party = await t.host.into(t.host.parties).insert(
            PartiesCompanion.insert(
                name: 'شركة النور', globalId: Value('party-$order')));
        ok(await onOrder(b, order, 'customer', {'customerGid': 'party-$order'}));
        saved = await row('table_orders', order);
        expect(saved['customer_id'], party);
        expect(saved['customer_name'], isNull);

        final unknown =
            await onOrder(a, order, 'customer', {'customerGid': 'nobody'});
        expect(unknown.status, 404, reason: '$unknown');
        ok(await onOrder(a, order, 'customer', {}));
        expect((await row('table_orders', order))['customer_id'], isNull);
      });

      test('why an order was cancelled stays on it', () async {
        final order = await a.serve(0, {m.plain(0): 1}, taxed: false);
        ok(await a.run(TableOp.cancel, {'orderGid': order},
            body: {'reason': 'غادر الضيوف'}));
        final saved = await row('table_orders', order);
        expect(saved['status'], 'cancelled');
        expect(saved['cancel_reason'], 'غادر الضيوف');
      });

      // ── partly paid orders ──────────────────────────────────────────────

      /// 31.000 on [table], of which 10.000 is paid by the first guest.
      Future<String> partlyPaid(int table) async {
        final order = await a.serve(
            table, {m.plain(0): 1, m.plain(1): 1, m.plain(3): 2},
            taxed: false);
        final payment = newPaymentGid();
        ok(await a.run(TableOp.reservePayment, {'orderGid': order}, body: {
          'parts': [
            {'paymentGid': payment, 'amount': 10.0, 'splitLabel': 'ضيف 1'},
          ],
        }));
        ok(await a.sell(
            a.invoice({m.plain(0): 1}, [payment], taxed: false)));
        return order;
      }

      test('merging an order with 10.000 paid of 31.000 carries the payment '
          'once, with no new invoice or entry, and the rest is collected',
          () async {
        final source = await partlyPaid(0);
        final sourceId = (await m.order(source)).id;
        final target = await b.serve(1, {m.plain(2): 2}, taxed: false);
        final before = await m.books();
        final entries = await count('journal_entries');
        final invoices = await count('sales_invoices');

        ok(await a.run(TableOp.merge, {'orderGid': source},
            body: {'targetOrderGid': target}));

        expect((await m.books()).since(before), Books.nothing);
        expect(await count('journal_entries'), entries);
        expect(await count('sales_invoices'), invoices);
        final merged = await m.order(target);
        expect(merged.paidAmount, 10);
        expect((await m.order(source)).paidAmount, 0);
        final session = TableSessionService(t.host);
        expect(await session.effectiveTotal(merged.id), 35);
        expect(await session.amountDue(merged.id), 25);
        final payment = (await session.paymentsFor(merged.id)).single;
        expect(payment.sourceTableOrderId, sourceId);
        expect(await session.paymentsFor(sourceId), isEmpty);
        expect([await m.tableStatus(0), await m.tableStatus(1)],
            ['available', 'occupied']);
        expect(await t.invariantViolations(), isEmpty);

        expect(
            await b.collect(target, {m.plain(1): 1, m.plain(3): 2, m.plain(2): 2},
                taxed: false),
            'paid');
        expect((await m.order(target)).paidAmount, 35);
        expect(await m.tableStatus(1), 'paid');
        expect(await t.invariantViolations(), isEmpty);
      });

      test('a merge that would change what is left to pay is refused once '
          'something is paid', () async {
        final source = await partlyPaid(0);
        final target = await b.serve(1, {m.plain(1): 2}, taxed: false);
        ok(await b.run(TableOp.discount, {'orderGid': target},
            body: {'type': 'percent', 'value': 10}));

        final refused = await a.run(TableOp.merge, {'orderGid': source},
            body: {'targetOrderGid': target});

        expect(refused.status, 409, reason: '$refused');
        expect((await m.order(source)).paidAmount, 10);
        expect((await m.order(target)).paidAmount, 0);
        expect((await m.liveOn(0)).single.globalId, source);
      });

      test('an order with 10.000 paid moves whole to a free table', () async {
        final order = await partlyPaid(0);
        final before = await m.books();

        ok(await b.run(TableOp.transfer, {'orderGid': order},
            body: {'toTableGid': t.seed.tableGids[5]}));

        expect((await m.books()).since(before), Books.nothing);
        final moved = (await m.liveOn(5)).single;
        expect([moved.globalId, moved.paidAmount], [order, 10.0]);
        expect(await TableSessionService(t.host).amountDue(moved.id), 21);
        expect([await m.tableStatus(0), await m.tableStatus(5)],
            ['available', 'occupied']);
        expect(await t.invariantViolations(), isEmpty);
      });

      test('a paid table is neither moved nor merged', () async {
        final paid = await a.serve(0, {m.plain(0): 1}, taxed: false);
        expect(await a.collect(paid, {m.plain(0): 1}, taxed: false), 'paid');
        final other = await a.serve(1, {m.plain(2): 1}, taxed: false);

        for (final refused in [
          await a.run(TableOp.transfer, {'orderGid': paid},
              body: {'toTableGid': t.seed.tableGids[5]}),
          await a.run(TableOp.merge, {'orderGid': paid},
              body: {'targetOrderGid': other}),
          await a.run(TableOp.merge, {'orderGid': other},
              body: {'targetOrderGid': paid}),
        ]) {
          expect(refused.status, 409, reason: '$refused');
        }
        expect(await m.tableStatus(0), 'paid');
      });

      // ── bookings ────────────────────────────────────────────────────────

      test('the main announces the second tables feature', () async {
        final health = await t.branchA.health();
        expect(health.json['hostFeatures'],
            containsAll(['tables_host_v1', 'tables_host_v2']));
      });

      test('a table is reserved during its booking only', () async {
        final now = DateTime.now();
        ok(await book(a, 0, now.subtract(const Duration(minutes: 5))));
        ok(await book(a, 1, now.add(const Duration(hours: 3))));
        ok(await book(b, 2, now.subtract(const Duration(minutes: 29)),
            minutes: 30));
        expect([
          for (final i in [0, 1, 2, 3]) await shownStatus(i),
        ], ['reserved', 'available', 'reserved', 'available']);

        await t.host.customStatement(
            'UPDATE table_bookings SET duration_min = 20 '
            'WHERE table_id = ${t.seed.tableIds[2]}');
        expect(await shownStatus(2), 'available');
      });

      test('two bookings of one table never overlap, from two devices at once '
          'neither; one after the other does not overlap', () async {
        final at = DateTime.now().add(const Duration(hours: 4));
        final race = await Future.wait([
          book(a, 0, at, name: 'أحمد'),
          book(b, 0, at.add(const Duration(minutes: 30)), name: 'سعاد'),
        ]);
        expect([for (final r in race) r.status]..sort(), [200, 409],
            reason: '$race');
        final first = DateTime.fromMillisecondsSinceEpoch(
            ((await bookings()).single['starts_at']! as int) * 1000);

        for (final (start, minutes) in [
          (first.subtract(const Duration(minutes: 30)), 31),
          (first.add(const Duration(minutes: 89)), 10),
          (first.add(const Duration(minutes: 10)), 10),
        ]) {
          final again = await book(a, 0, start, minutes: minutes);
          expect(again.status, 409, reason: '$start $minutes: $again');
        }
        ok(await book(a, 0, first.add(const Duration(minutes: 90))));
        ok(await book(a, 0, first.subtract(const Duration(minutes: 30)),
            minutes: 30));
        ok(await book(a, 1, first));
        expect(await bookings(), hasLength(4));
      });

      test('the guests arrive: one session with their name and count, and the '
          'booking is seated', () async {
        ok(await book(a, 0, DateTime.now().add(const Duration(minutes: 10))));
        final gid = (await bookings()).single['global_id']! as String;

        final race = await Future.wait(
            [onBooking(a, gid, 'seat'), onBooking(b, gid, 'seat')]);

        expect([for (final r in race) r.status]..sort(), [200, 409],
            reason: '$race');
        final order = (await m.liveOn(0)).single;
        expect(order.guestCount, 4);
        expect(order.customerName, 'أحمد');
        expect(order.sessionNo, isNotEmpty);
        final booking = (await bookings()).single;
        expect([booking['status'], booking['table_order_id']],
            ['seated', order.id]);
        expect(race.firstWhere((r) => r.status == 200).json['orderGid'],
            order.globalId);
        final late = await onBooking(a, gid, 'cancel', {'reason': 'x'});
        expect(late.status, 409, reason: '$late');
      });

      test('a session opened on a reserved table is that booking, and nothing '
          'moves onto a reserved table', () async {
        ok(await book(
            a, 0, DateTime.now().subtract(const Duration(minutes: 5))));
        final elsewhere = await a.serve(1, {m.plain(0): 2}, taxed: false);

        final moved = await a.run(TableOp.transfer, {'orderGid': elsewhere},
            body: {'toTableGid': t.seed.tableGids[0]});
        expect(moved.status, 409, reason: '$moved');

        final order = await b.open(0);
        final booking = (await bookings()).single;
        expect([booking['status'], booking['table_order_id']],
            ['seated', (await m.order(order)).id]);
      });

      test('a booking is cancelled with a reason, or its guests never come; '
          'both free the table', () async {
        final now = DateTime.now().subtract(const Duration(minutes: 5));
        ok(await book(a, 0, now));
        final first = (await bookings()).single['global_id']! as String;
        final silent = await onBooking(a, first, 'cancel');
        expect(silent.status, 422, reason: '$silent');
        expect(await shownStatus(0), 'reserved');

        ok(await onBooking(a, first, 'cancel', {'reason': 'اعتذر الضيف'}));
        expect(await shownStatus(0), 'available');
        ok(await book(b, 0, now));
        final second = (await bookings()).last['global_id']! as String;
        ok(await onBooking(b, second, 'no-show'));

        expect(await shownStatus(0), 'available');
        expect([
          for (final r in await bookings()) (r['status'], r['cancel_reason']),
        ], [('cancelled', 'اعتذر الضيف'), ('no_show', null)]);
        ok(await book(a, 0, now));
      });

      test('a booking needs a guest, a real length, and a table that serves; '
          'one that has passed is not taken', () async {
        final soon = DateTime.now().add(const Duration(hours: 1));
        for (final refused in [
          await book(a, 0, soon, name: ' '),
          await book(a, 0, soon, minutes: 0),
          await book(a, 0, soon, more: {'guestCount': 0}),
          await book(a, 0, soon, more: {'startsAt': 'tomorrow'}),
          await book(a, 0, DateTime.now().subtract(const Duration(hours: 2))),
        ]) {
          expect(refused.status, inInclusiveRange(400, 422),
              reason: '$refused');
        }
        await t.host.updateTableStatus(t.seed.tableIds[3], 'out_of_service');
        final closed = await book(a, 3, soon);
        expect(closed.status, 409, reason: '$closed');
        expect(await bookings(), isEmpty);
      });

      test('the phone sees the table reserved and never whose booking it is',
          () async {
        ok(await book(
            a, 0, DateTime.now().subtract(const Duration(minutes: 5))));
        final phone = m.till(t.phone);
        final live = await phone.run(TableOp.live, const {});
        ok(live);
        expect(live.body, contains('reserved'));
        expect(live.body, isNot(contains('0790001122')));
        expect(live.body, isNot(contains('أحمد')));
        final write = await phone.post(
            '/api/m1/tables/${t.seed.tableGids[1]}/bookings', const {});
        expect(write.status, inInclusiveRange(400, 404), reason: '$write');
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
