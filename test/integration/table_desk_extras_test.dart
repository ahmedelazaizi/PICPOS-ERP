// The head of a table order and table bookings as a BRANCH DEVICE's own services
// do them: every write is a command to the main, the replica follows by the
// pull, and a main without `tables_host_v2` gets no command at all. SQLite and
// PostgreSQL mains.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 12))
library;

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/table_desk_providers.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/table_session_reader.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../helpers/fleet_harness.dart';
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('table desk on a branch of ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late ProviderContainer app;

      AppDatabase here() => t.fleet.cashier.db;
      int user() => t.fleet.userIds['cashier']!;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        for (final role in await t.host.getAllRoles()) {
          if (role.name != 'كاشير') continue;
          await t.host.setRolePermissions(role.id, {
            for (final p in await t.host.getPermissionsForRole(role.id)) p.id,
            for (final p in await t.host.getAllPermissions())
              if (p.code == 'pos_customer_select') p.id,
          }.toList());
        }
        app = ProviderContainer(
            overrides: [databaseProvider.overrideWithValue(here())]);
      });
      tearDownAll(() async {
        await fleetIdle(t);
        app.dispose();
        await t.dispose();
      });

      Future<void> atBranch() async {
        await fleetIdle(t);
        await t.fleet.use(t.fleet.cashier);
        if (!ServerProxy.instance.hasSessionToken(user())) {
          await ServerProxy.instance.acquireSession(
              userId: user(), username: 'cashier', password: kCashPw);
        }
        SyncInterceptor.currentUserId = user();
        await TableReplicaSync(here()).refresh();
        await fleetIdle(t);
      }

      setUp(() async {
        ApiRateLimiter.reset();
        await runAsMain(t);
        for (var i = 0; i < t.seed.tableIds.length; i++) {
          await m.clear(i);
        }
        await t.host.customStatement(
            "UPDATE table_bookings SET status = 'cancelled'");
        await atBranch();
      });

      Future<List<String>> rows(AppDatabase db, String table) async => [
            for (final r in await db
                .customSelect(
                    'SELECT global_id, row_version FROM $table ORDER BY global_id')
                .get())
              '${r.data['global_id']}:${r.data['row_version']}',
          ];

      /// The replica holds exactly what the main holds.
      Future<void> followsMain() async {
        await fleetIdle(t);
        for (final table in const ['table_orders', 'table_bookings']) {
          expect(await rows(here(), table), await rows(t.host, table),
              reason: table);
        }
      }

      Future<TableOrder> live(AppDatabase db, int table) async =>
          (await db.getActiveOrderForTable(t.seed.tableIds[table]))!;

      Future<int> open(int table) =>
          app.read(tableSessionServiceProvider).openTable(
              tableId: t.seed.tableIds[table],
              guestCount: 2,
              userId: user(),
              userName: '');

      test('guests and customer are written by the main and shown here',
          () async {
        final order = await open(0);
        final desk = app.read(tableSessionMetaServiceProvider);

        await desk.setGuestCount(
            orderId: order, guestCount: 6, userId: user(), userName: '');
        await desk.setCustomer(
            orderId: order,
            customerName: 'أبو سامي',
            userId: user(),
            userName: '');

        final hosted = await live(t.host, 0);
        expect([hosted.guestCount, hosted.customerName, hosted.customerId],
            [6, 'أبو سامي', null]);
        await followsMain();
        final shown = (await TableSessionReader(
          here(),
          app.read(tableSessionServiceProvider),
          app.read(tableKitchenDispatchProvider),
        ).read())[t.seed.tableIds[0]]!;
        expect([shown.guestCount, shown.customerName, shown.sessionNo],
            [6, 'أبو سامي', hosted.sessionNo]);
      });

      test('a registered customer whose number differs here is the same party '
          'on the main', () async {
        await fleetIdle(t);
        await t.host.into(t.host.parties).insert(PartiesCompanion.insert(
            name: 'شركة النور', globalId: Value('desk-party-${engine.name}')));
        final local = await here().into(here().parties).insert(
            PartiesCompanion.insert(
                id: const Value(987654),
                name: 'شركة النور',
                globalId: Value('desk-party-${engine.name}')));
        final order = await open(0);

        await app.read(tableSessionMetaServiceProvider).setCustomer(
            orderId: order, customerId: local, userId: user(), userName: '');

        final hosted = await live(t.host, 0);
        final party = await (t.host.select(t.host.parties)
              ..where((p) => p.id.equals(hosted.customerId!)))
            .getSingle();
        expect(party.globalId, 'desk-party-${engine.name}');
      });

      test('a booking made here is taken on the main; the guests are seated '
          'from here', () async {
        final service = app.read(tableBookingServiceProvider);
        await service.book(
          TableBookingDraft(
            tableId: t.seed.tableIds[0],
            guestName: 'أحمد',
            guestCount: 4,
            startsAt: DateTime.now().add(const Duration(minutes: 5)),
            durationMin: 90,
            phone: '0790001122',
          ),
          userId: user(),
          userName: '',
        );
        await followsMain();
        final booking = (await service.watchWaiting().first).single;
        expect(booking.guestName, 'أحمد');

        await expectLater(
            service.book(
              TableBookingDraft(
                tableId: t.seed.tableIds[0],
                guestName: 'سعاد',
                guestCount: 2,
                startsAt: DateTime.now().add(const Duration(minutes: 60)),
                durationMin: 30,
              ),
              userId: user(),
              userName: '',
            ),
            throwsA(isA<TableTransitionException>().having(
                (e) => e.message, 'message', contains('أحمد'))));

        final order = await service.seat(
            bookingId: booking.id, userId: user(), userName: '');
        expect(order, (await live(here(), 0)).id);
        expect((await live(t.host, 0)).guestCount, 4);
        await followsMain();
        expect(await service.watchWaiting().first, isEmpty);
      });

      test('a main without tables_host_v2: no buttons, no command, and nothing '
          'written here', () async {
        final order = await open(0);
        expect(await app.refresh(tablesHostV2Provider.future), isTrue);
        final paths = <String>[];
        final old = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        old.listen((request) async {
          paths.add(request.uri.path);
          request.response
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'status': 'ok',
              'hostFeatures': const ['tables_host_v1'],
            }));
          await request.response.close();
        });
        await fleetIdle(t);
        final before = [
          await rows(here(), 'table_orders'),
          await rows(here(), 'table_bookings'),
          await rows(here(), 'sync_outbox').catchError((_) => <String>[]),
        ];
        NetworkService.instance.setServerAddress('127.0.0.1', port: old.port);
        final needsV2 = throwsA(isA<TableApiException>().having(
            (e) => e.code, 'code', TableErrorCode.hostNeedsV2));
        try {
          expect(await app.refresh(tablesHostV2Provider.future), isFalse);
          await expectLater(
              app.read(tableSessionMetaServiceProvider).setGuestCount(
                  orderId: order, guestCount: 5, userId: 1, userName: ''),
              needsV2);
          await expectLater(
              app.read(tableSessionMetaServiceProvider).setCustomer(
                  orderId: order,
                  customerName: 'x',
                  userId: 1,
                  userName: ''),
              needsV2);
          await expectLater(
              app.read(tableBookingServiceProvider).book(
                  TableBookingDraft(
                      tableId: t.seed.tableIds[1],
                      guestName: 'x',
                      guestCount: 1,
                      startsAt: DateTime.now(),
                      durationMin: 30),
                  userId: 1,
                  userName: ''),
              needsV2);
        } finally {
          NetworkService.instance
              .setServerAddress('127.0.0.1', port: t.fleet.port);
          await old.close(force: true);
        }
        expect(paths.toSet(), {'/api/health'});
        expect([
          await rows(here(), 'table_orders'),
          await rows(here(), 'table_bookings'),
          await rows(here(), 'sync_outbox').catchError((_) => <String>[]),
        ], before);
      });

      test('a partly paid order merged from here carries its payment into the '
          'replica', () async {
        await fleetIdle(t);
        final till = m.till(t.branchA);
        final source =
            await till.serve(0, {m.plain(0): 1, m.plain(1): 1}, taxed: false);
        final payment = newPaymentGid();
        final held = await till.run(
            TableOp.reservePayment, {'orderGid': source}, body: {
          'parts': [
            {'paymentGid': payment, 'amount': 10.0, 'splitLabel': 'ضيف 1'},
          ],
        });
        expect(held.status, 200, reason: '$held');
        final sold =
            await till.sell(till.invoice({m.plain(0): 1}, [payment], taxed: false));
        expect(sold.status, 200, reason: '$sold');
        await till.serve(1, {m.plain(2): 1}, taxed: false);
        await atBranch();

        final session = app.read(tableSessionServiceProvider);
        await session.mergeOrders(
            sourceTableId: t.seed.tableIds[0],
            targetTableId: t.seed.tableIds[1],
            userId: user(),
            userName: '');

        final merged = await live(here(), 1);
        expect(merged.paidAmount, 10);
        expect(await session.amountDue(merged.id), 17);
        expect([
          for (final p in await session.paymentsFor(merged.id)) p.globalId,
        ], [payment]);
        await followsMain();
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
