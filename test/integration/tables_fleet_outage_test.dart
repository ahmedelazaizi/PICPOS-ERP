// Tables fleet, the network and the main going away (matrix F-04, F-09, F-10,
// F-13, F-18, F-23, F-25 in D:\qa\restaurant_net\design.md §5): the production
// services of a branch device over a real socket, its live channel included, and
// a main whose process is killed in the middle of an invoice (PostgreSQL only:
// the SQLite main here lives in memory).
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 20))
library;

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:picpos_erp/core/utils/uuid_v7.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/models/split_plan.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/api/api_rate_limiter.dart';
import 'package:picpos_erp/services/client_write_interceptor.dart';
import 'package:picpos_erp/services/server_proxy.dart';
import 'package:picpos_erp/services/split_settlement_runner.dart';
import 'package:picpos_erp/services/table_checkout_coordinator.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_replica_sync.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';
import 'package:picpos_erp/services/websocket_sync_client.dart';

import '../helpers/fleet_harness.dart';
import '../pg_e2e/pg_world.dart' show rawPg;
import '../support/fleet_harness.dart';
import '../support/table_fleet_money.dart';

/// The production services of one device; [start] makes it the running one.
class _Device {
  _Device(this.t, this.device, this.user, this.password)
      : providers = ProviderContainer(
            overrides: [databaseProvider.overrideWithValue(device.db)]);
  final TableFleet t;
  final FleetDevice device;
  final String user;
  final String password;
  final ProviderContainer providers;

  AppDatabase get db => device.db;
  int get userId => t.fleet.userIds[user]!;
  TableSessionService get session =>
      providers.read(tableSessionServiceProvider);
  TableCheckoutCoordinator get checkout =>
      providers.read(tableCheckoutCoordinatorProvider);

  Future<void> start() async {
    await fleetIdle(t);
    await t.fleet.use(device);
    if (!ServerProxy.instance.hasSessionToken(userId)) {
      await ServerProxy.instance.acquireSession(
          userId: userId, username: user, password: password);
    }
    SyncInterceptor.currentUserId = userId;
  }

  /// The order of [table] as this device holds it, or `null`.
  Future<TableOrder?> order(int table) =>
      db.getActiveOrderForTable(t.seed.tableIds[table]);

  Future<String> tableStatus(int table) async =>
      (await (db.select(db.restaurantTables)
                ..where((r) => r.id.equals(t.seed.tableIds[table])))
              .getSingle())
          .status;

  Future<int?> sell(int order, Map<int, double> quantities) async {
    final items = [
      for (final i in await db.getTableOrderItems(order))
        if ((quantities[i.id] ?? 0) > 0)
          CartItemEntity(
            productId: i.productId,
            productName: 'dish',
            productCode: 'dish',
            quantity: quantities[i.id]!,
            unitPrice: i.unitPrice,
          ),
    ];
    final total = items.fold<double>(0, (s, i) => s + i.quantity * i.unitPrice);
    final result = await providers
        .read(salesRepositoryProvider)
        .completeSalesTransaction(SaleRequest(
          items: items,
          warehouseId: (await db.select(db.warehouses).get()).first.id,
          branchId: t.fleet.branch1,
          userId: userId,
          paymentMethod: 'cash',
          paidAmount: total,
          cashAmount: total,
          cashOutsideDrawer: true, // no shift is opened in this fleet
          taxEnabled: false,
          saleType: kTableSaleType,
          globalId: UuidV7.generate(),
          tablePaymentGids: session.takeHeldPaymentGids(kTableSaleType),
        ));
    await fleetIdle(t);
    if (result.invoiceId == null) {
      throw SplitSaleRejected(result.errorMessage ?? '');
    }
    return result.invoiceId;
  }
}

/// A split by dishes as the split dialog drives it, without its widgets.
class _SplitPort implements SplitSettlementPort {
  _SplitPort(this.device, this.order, this.assignment);
  final _Device device;
  final int order;

  /// `order item -> guest`.
  final Map<int, int> assignment;
  final settled = <String>[];
  Map<int, double> _filled = const {};

  /// Runs before each hold; the outage test cuts the main here.
  Future<void> Function()? beforeHold;

  @override
  Future<SplitPlan> buildPlan() => device.checkout.buildSplitPlan(
      orderId: order,
      mode: SplitMode.byItems,
      ways: 3,
      assignment: assignment);

  @override
  Future<List<SplitPart>> unsettledParts(SplitPlan plan) =>
      device.checkout.unsettledParts(orderId: order, plan: plan);

  @override
  Future<int?> settledInvoiceId() => device.checkout.settledInvoiceId(order);

  @override
  Future<int> reservePart(SplitPart part) async {
    await beforeHold?.call();
    final held = await device.checkout.reservePart(orderId: order, part: part);
    await fleetIdle(device.t);
    return held;
  }

  @override
  Future<List<int>> reserveParts(List<SplitPart> parts) =>
      device.checkout.reserveParts(orderId: order, parts: parts);

  @override
  Future<void> confirmPart(int reservationId, int invoiceId) async {
    await device.checkout
        .confirmPart(reservationId: reservationId, invoiceId: invoiceId);
    await fleetIdle(device.t);
  }

  @override
  Future<void> releaseReservations(List<int> reservationIds) =>
      device.checkout.releaseReservations(reservationIds);

  @override
  Future<double> fillCart(Map<int, double>? itemQuantities) async {
    _filled = itemQuantities!;
    var total = 0.0;
    for (final i in await device.db.getTableOrderItems(order)) {
      total += (_filled[i.id] ?? 0) * i.unitPrice;
    }
    return total;
  }

  @override
  Future<SplitCharge?> choosePayment(double chargeTotal) async =>
      () async => (await device.sell(order, _filled))!;

  @override
  void onPartSettled(SplitPart part) => settled.add(part.label);
}

void main() {
  setUpAll(bindTableFleetEnvironment);

  for (final engine in FleetEngine.values) {
    group('fleet outages on ${engine.name}', () {
      late TableFleet t;
      late FleetMoney m;
      late _Device a;
      late _Device b;
      late Till wireA;
      late Till wireB;
      late Till phone;

      setUpAll(() async {
        t = await TableFleet.start(engine: engine);
        m = await FleetMoney.seed(t);
        a = _Device(t, t.fleet.cashier, 'cashier', kCashPw);
        b = _Device(t, t.fleet.accountant, 'accountant', kAcctPw);
        wireA = m.till(t.branchA);
        wireB = m.till(t.branchB);
        phone = m.till(t.phone);
        debugKitchenTicketPrinter = (_) async {};
      });
      tearDownAll(() async {
        debugKitchenTicketPrinter = null;
        await fleetIdle(t);
        a.providers.dispose();
        b.providers.dispose();
        await t.dispose();
      });
      setUp(ApiRateLimiter.reset);
      tearDown(() async {
        await fleetIdle(t);
        expect(t.faults.armed, 0, reason: 'a fault never fired');
        final broken = await t.invariantViolations();
        await runAsMain(t);
        for (var i = 0; i < 6; i++) {
          await m.clear(i);
        }
        expect(broken, isEmpty);
      });

      Future<List<SalesInvoiceData>> tableInvoices() =>
          (t.host.select(t.host.salesInvoices)
                ..where((i) => i.saleType.equals(kTableSaleType))
                ..orderBy([(i) => OrderingTerm.asc(i.id)]))
              .get();

      /// How long until [ready]; fails after [limit].
      Future<Duration> until(String what, Future<bool> Function() ready,
          {Duration limit = const Duration(seconds: 5)}) async {
        final watch = Stopwatch()..start();
        while (!await ready()) {
          if (watch.elapsed > limit) fail('$what: not within $limit');
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        return watch.elapsed;
      }

      test('F-04 F-18 A opens table 5 for 35.000: the main, B by its live channel '
          'and the phone show it within 5 s; so does a ticket status', () async {
        await b.start();
        final channel = WebSocketSyncClient.instance
          ..afterConnectOverride = () async {};
        addTearDown(() {
          channel
            ..disconnect()
            ..afterConnectOverride = null;
        });
        channel.connect();
        await until('the live channel', () async => channel.connected.value);
        expect(await b.order(4), isNull);
        t.faults.latency = const Duration(milliseconds: 60);
        addTearDown(() => t.faults.latency = Duration.zero);

        final order = await wireA.open(4);
        final sent = TableCartResult.fromJson((await wireA.cart(
                order, {m.plain(0): 2, m.plain(1): 1},
                kitchen: true))
            .json);

        final onB = await until('table 5 on B', () async {
          final here = await b.order(4);
          return here != null &&
              here.globalId == order &&
              await b.session.effectiveTotal(here.id) == 35;
        });
        expect(await b.tableStatus(4), 'occupied');
        expect((await m.liveOn(4)).single.globalId, order);
        final live = TableLiveSnapshot.fromJson(
            (await phone.run(TableOp.live, const {})).json);
        expect(live.orders.singleWhere((o) => o.gid == order).total, 35);
        // The order exists: B cannot open a second one.
        expect((await wireB.tryOpen(4)).status, 409);

        final ticket = sent.tickets.single.workOrderGid;
        Future<String?> statusOnB() async => (await (b.db.select(b.db.workOrders)
                  ..where((w) => w.globalId.equals(ticket)))
                .getSingleOrNull())
            ?.status;
        await until('the ticket on B', () async => await statusOnB() != null);
        final changed = await wireA.run(
            TableOp.workOrderStatus, {'workOrderGid': ticket},
            body: {'status': 'preparing'});
        expect(changed.status, 200, reason: '$changed');
        final status = await until('the ticket status on B',
            () async => await statusOnB() == 'preparing');
        // ignore: avoid_print
        print('F-04 ${engine.name}: on B after ${onB.inMilliseconds} ms; '
            'F-18: ${status.inMilliseconds} ms');
      });

      test('F-09 the network is cut: table commands are refused and leave no '
          'row, a quick sale waits and arrives once', () async {
        await a.start();
        final before = await TableFleet.branchTableRows(a.db);
        await fleetIdle(t);
        await t.fleet.mainDown();

        await expectLater(
            a.session.openTable(
                tableId: t.seed.tableIds[0],
                guestCount: 1,
                userId: a.userId,
                userName: a.user),
            throwsA(isA<TableApiException>()
                .having((e) => e.code, 'code', TableErrorCode.hostUnreachable)
                .having((e) => e.message, 'message', contains('لم يُحفظ شيء'))));
        expect(await TableFleet.branchTableRows(a.db), before);

        const gid = 'fleet-quick-sale-offline';
        // The fleet's line is taxable; its quick sale is not a tax test.
        await t.host.customStatement(
            'UPDATE products SET tax_exempt = 1 WHERE id = ${t.fleet.saleProductId}');
        expect(
            await t.fleet.sell(a.device,
                invoiceNo: 'OFF-1', globalId: gid, total: 6, username: a.user),
            isNull);
        final queued = await a.db.select(a.db.syncOutbox).get();
        expect(queued.where((r) => r.payload.contains(gid)).single.status,
            'pending');

        await t.fleet.mainUp();
        await a.start();
        await t.fleet.startWorker(a.device);
        await t.fleet.drain(a.device);
        final arrived = await (t.host.select(t.host.salesInvoices)
              ..where((i) => i.globalId.equals(gid)))
            .get();
        expect(arrived.single.total, 6);
      });

      test('F-10 the main changes and closes a table while A is away: A sees it '
          'free within 5 s of the return, with no dead row', () async {
        final order = await wireA.serve(
            1, {m.plain(0): 1, m.plain(1): 1},
            taxed: false);
        await a.start();
        await TableReplicaSync(a.db).refresh();
        final here = (await a.order(1))!;
        expect(await a.db.getTableOrderItems(here.id), hasLength(2));
        await fleetIdle(t);
        await t.fleet.mainDown();

        await runAsMain(t);
        final main = MainTill(m);
        addTearDown(main.providers.dispose);
        final id = (await m.order(order)).id;
        await t.host.removeTableOrderItem(id, m.plain(1).id);
        final paid = await main.collect(id, post: () => main.sell(id, taxed: false));
        expect(paid.status, TableSettleStatus.success, reason: main.saleError);
        await main.session.closeTable(
            tableId: t.seed.tableIds[1], userId: 1, userName: 'main');

        await t.fleet.mainUp();
        await a.start();
        final watch = Stopwatch()..start();
        await TableReplicaSync(a.db).refresh(); // what the 5 s watch runs
        expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
        expect(await a.tableStatus(1), 'available');
        expect(await a.order(1), isNull);
        final row = await (a.db.select(a.db.tableOrders)
              ..where((o) => o.globalId.equals(order)))
            .getSingle();
        expect(row.status, 'closed');
        // ignore: avoid_print
        print('F-10 ${engine.name}: ${watch.elapsedMilliseconds} ms');
      });

      test('F-13 a split of three dishes is cut after the second share: the '
          'third is refused, and on return only the third is collected',
          () async {
        final order = await wireA.serve(
            2, {m.plain(0): 1, m.plain(1): 1, m.plain(3): 1},
            taxed: false);
        await a.start();
        await TableReplicaSync(a.db).refresh();
        await fleetIdle(t);
        final here = (await a.order(2))!.id;
        final items = await a.db.getTableOrderItems(here);
        final before = await m.books();
        final port = _SplitPort(
            a, here, {for (final (i, item) in items.indexed) item.id: i});
        port.beforeHold = () async {
          if (port.settled.length == 2 && t.fleet.main.isServing) {
            await fleetIdle(t);
            await t.fleet.mainDown();
          }
        };

        final cut = await SplitSettlementRunner(port).run(previewSum: 28);

        expect((cut.status, cut.settledCount), (SplitRunStatus.aborted, 2),
            reason: '${cut.message}');
        expect((await m.books()).since(before)['invoices'], 2);

        await t.fleet.mainUp();
        await a.start();
        port.beforeHold = null;
        final resumed = await SplitSettlementRunner(port).run(previewSum: 28);
        expect(
            (resumed.status, resumed.settledCount), (SplitRunStatus.success, 1),
            reason: '${resumed.message}');
        expect(port.settled.toSet(), hasLength(3));
        final added = (await m.books()).since(before);
        expect((added['invoices'], added['sales'], added['settled']),
            (3, 28, 3));
        expect((await m.order(order)).paidAmount, 28);
        await fleetIdle(t);
        final again = await SplitSettlementRunner(port).run(previewSum: 28);
        expect(again.status, SplitRunStatus.alreadyComplete);
      });

      test('F-23 a table sale an old device queued before the upgrade: refused '
          'on arrival, kept with its reason, never marked as synced', () async {
        await a.start();
        await fleetIdle(t);
        final before = (await tableInvoices()).length;
        await t.fleet.mainDown();
        final old = wireA.invoice({m.plain(0): 1}, null);
        final gid = old['globalId']! as String;
        await ClientWriteInterceptor.submitSale({...old});
        await t.fleet.mainUp();
        await a.start();
        await t.fleet.startWorker(a.device);
        await t.fleet.drain(a.device);

        final row = (await a.db.select(a.db.syncOutbox).get())
            .singleWhere((r) => r.payload.contains(gid));
        expect(row.status, 'dead_letter', reason: row.lastError);
        expect(row.lastError, contains('حجز دفعة'));
        expect(await tableInvoices(), hasLength(before));
      });

      if (engine == FleetEngine.sqlite) return; // its main lives in memory

      test('F-25 the main is killed while it writes the invoice: nothing is half '
          'written, the hold stands, and the same invoice is taken once',
          () async {
        await runAsMain(t);
        final order = await wireA.serve(3, {m.dish: 1});
        final before = await m.books();
        final gid = newPaymentGid();
        expect((await wireA.hold(order, {gid: 100})).status, 200);
        final sale = wireA.invoice({m.dish: 1}, [gid]);
        final key = newTableCommandKey();

        // Hold the dish's stock row: the invoice is already inserted when its
        // transaction gets here, and there the main dies.
        final killer = await rawPg();
        try {
          await killer.execute('BEGIN');
          await killer.execute('SELECT id FROM inventory_balances '
              'WHERE product_id = ${m.dish.id} FOR UPDATE');
          t.faults.dropResponse('POST', '/api/sales');
          final lost = expectLater(wireA.sell(sale, key: key),
              throwsA(isA<http.ClientException>()));
          int? victim;
          await until('the invoice waits for the stock row', () async {
            final waiting = await killer.execute(
                'SELECT pid, query FROM pg_stat_activity WHERE datname = '
                "current_database() AND wait_event_type = 'Lock'");
            victim = waiting.firstOrNull?[0] as int?;
            return victim != null;
          });
          await killer.execute('SELECT pg_terminate_backend($victim)');
          await killer.execute('ROLLBACK');
          await lost;
        } finally {
          await killer.close();
        }
        await t.restartMain();

        expect((await m.books()).since(before), Books.nothing);
        expect((await wireA.payment(gid)).status, TablePaymentStatus.pending);
        expect((await m.order(order)).paidAmount, 100);
        // Nobody can collect over the hold, or close the table under it.
        expect(await wireB.collect(order, {m.dish: 1}),
            TableErrorCode.paymentInProgress.wire);
        expect((await wireB.run(TableOp.close, {'orderGid': order})).status, 409);

        final again = await wireA.sell(sale, key: key);
        expect(again.status, 200, reason: '$again');
        expect((await m.books()).since(before), Books.oneDish);
        expect((await wireA.payment(gid)).invoiceGlobalId, sale['globalId']);
      });

      test('F-25 the main is killed after the invoice committed: the device asks, '
          'finds it settled, and sending again adds nothing', () async {
        await runAsMain(t);
        final order = await wireA.serve(3, {m.dish: 1});
        final before = await m.books();
        final gid = newPaymentGid();
        expect((await wireA.hold(order, {gid: 100})).status, 200);
        final sale = wireA.invoice({m.dish: 1}, [gid]);
        final key = newTableCommandKey();
        t.faults.dropResponse('POST', '/api/sales');
        await expectLater(
            wireA.sell(sale, key: key), throwsA(isA<http.ClientException>()));
        await fleetIdle(t);
        await t.restartMain();

        final state = await wireA.payment(gid);
        expect((state.status, state.invoiceGlobalId),
            (TablePaymentStatus.settled, sale['globalId']));
        final again = await wireA.sell(sale, key: key);
        expect((again.status, again.json['serverId']), (200, state.invoiceId));
        expect((await m.books()).since(before), Books.oneDish);
        expect((await wireB.collect(order, {m.dish: 1})), isNot('paid'));
      });

      test('F-25 the main dies between its own hold and its invoice: the hold is '
          'there after the start, and is resolved once', () async {
        await runAsMain(t);
        final order = await wireA.serve(3, {m.dish: 1});
        final id = (await m.order(order)).id;
        final before = await m.books();
        final dying = MainTill(m);
        await dying.session.reservePayment(orderId: id, amount: 100);
        await fleetIdle(t);
        await t.restartMain();
        dying.providers.dispose();

        final main = MainTill(m);
        addTearDown(main.providers.dispose);
        final held = (await main.session.pendingReservations(id)).single;
        expect(held.amount, 100);
        expect((await main.collect(id)).status, TableSettleStatus.rejected);
        expect(await wireA.collect(order, {m.dish: 1}),
            TableErrorCode.paymentInProgress.wire);

        await main.session
            .releaseReservation(reservationId: held.id, reason: 'after a crash');
        final paid = await main.collect(id);
        expect(paid.status, TableSettleStatus.success, reason: main.saleError);
        expect((await m.books()).since(before), Books.oneDish);
      });
    }, skip: engine == FleetEngine.postgres ? pgFleetSkip : false);
  }
}
