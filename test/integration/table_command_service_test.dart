// The main's table executor (`TableCommandService`) through its wire contract,
// on SQLite and on PostgreSQL (two connections = two real writers).
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 5))
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_command_service.dart';
import 'package:picpos_erp/services/tables_net/table_gid_backfill.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../pg_e2e/pg_world.dart' show extraPg, rawPg;
import '../support/fleet_harness.dart';

Matcher _refused(TableErrorCode code) =>
    throwsA(isA<TableApiException>().having((e) => e.code, 'code', code));

void _suite(FleetEngine engine) {
  late AppDatabase db, other;
  late TableCommandService host, peer;
  late RestaurantSeed seed;
  late TableActor actor;
  late int invoice;
  final broadcasts = <List<String>>[];

  String k() => newTableCommandKey();

  setUpAll(() async {
    if (engine == FleetEngine.postgres) {
      final admin = await rawPg();
      await admin.execute('DROP SCHEMA public CASCADE');
      await admin.execute('CREATE SCHEMA public');
      await admin.close();
      db = extraPg();
      await db.customSelect('SELECT 1').get();
      other = extraPg();
      await other.customSelect('SELECT 1').get();
    } else {
      db = other = AppDatabase.forTesting();
    }
    host = TableCommandService(db, onCommitted: broadcasts.add);
    peer = TableCommandService(other);
    seed = await RestaurantSeed.apply(db);
    await db.setSetting('pos_default_tax_rate', '0.16');
    final role =
        await db.into(db.roles).insert(RolesCompanion.insert(name: 'cmd'));
    final user = await db.createUser(
        username: 'cmd', password: 'pw', displayName: 'نادل', roleId: role);
    actor = TableActor(
        userId: user,
        userName: 'نادل',
        origin: TableOrigin.branch,
        canDiscount: true);
    final warehouse = await db
        .into(db.warehouses)
        .insert(WarehousesCompanion.insert(name: 'cmd'));
    invoice = await db.into(db.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
            invoiceNumber: 'CMD-1',
            warehouseId: warehouse,
            userId: user,
            invoiceDate: DateTime.now()));
  });

  tearDownAll(() async {
    await db.close();
    if (!identical(db, other)) await other.close();
  });

  // Every test starts from six free tables.
  setUp(() async {
    await db.customStatement("UPDATE table_orders SET status = 'cancelled' "
        "WHERE status IN ('open', 'bill_requested')");
    for (final id in seed.tableIds) {
      await db.updateTableStatus(id, 'available');
    }
    broadcasts.clear();
  });

  Future<TableOrderView> open(int table, {List<int> products = const []}) async {
    final result = await host.open(
        actor,
        OpenTableCommand(
            idempotencyKey: k(),
            tableGid: seed.tableGids[table],
            guestCount: 2));
    for (final p in products) {
      await db.addOrUpdateTableOrderItem(
          orderId: result.orders.single.id,
          productId: seed.productIds[p],
          quantity: 2,
          unitPrice: RestaurantSeed.prices[p]);
    }
    return (await host.live(actor))
        .orders
        .singleWhere((o) => o.gid == result.orderGid);
  }

  Future<String> tableStatus(int table) async =>
      (await (db.select(db.restaurantTables)
                ..where((t) => t.id.equals(seed.tableIds[table])))
              .getSingle())
          .status;

  Future<int> count(String sql) async =>
      (await db.customSelect(sql).getSingle()).data.values.single! as int;

  test('open: gids, the main\'s tax rate, a log line and one broadcast',
      () async {
    final order = await open(0, products: [0]);

    expect(order.tableGid, seed.tableGids[0]);
    expect(order.taxRate, 0.16);
    expect(order.waiterUserId, actor.userId);
    expect(order.items.single.gid, isNotEmpty);
    expect(order.items.single.productGid, seed.productGids[0]);
    expect(order.total, 20);
    expect(await tableStatus(0), 'occupied');
    expect(broadcasts, [kTableNetTables]);
    final log = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('table_open'))
          ..orderBy([(l) => OrderingTerm.desc(l.id)])
          ..limit(1))
        .getSingle();
    expect((log.userId, log.entityId), (actor.userId, seed.tableIds[0]));
  });

  test('two devices open one table, x200: one order, the other is refused',
      () async {
    var doubled = 0;
    for (var i = 0; i < 200; i++) {
      Future<Object> attempt(TableCommandService s) async {
        try {
          return await s.open(
              actor,
              OpenTableCommand(
                  idempotencyKey: k(),
                  tableGid: seed.tableGids[1],
                  guestCount: 1));
        } on TableApiException catch (e) {
          return e.code;
        }
      }

      final results = await Future.wait([attempt(host), attempt(peer)]);
      expect(results, contains(TableErrorCode.transitionRejected),
          reason: 'round $i');
      final won = results.whereType<TableCommandResult>().toList();
      if (won.length != 1) doubled++;
      await host.cancel(actor,
          CancelOrderCommand(idempotencyKey: k(), orderGid: won.first.orderGid!));
    }
    expect(doubled, 0);
  });

  test('the same key again returns the stored result and changes nothing',
      () async {
    final command = OpenTableCommand(
        idempotencyKey: k(), tableGid: seed.tableGids[2], guestCount: 3);
    final first = await host.open(actor, command);
    final orders = await count('SELECT COUNT(*) FROM table_orders');
    final logs = await count('SELECT COUNT(*) FROM activity_logs');

    final again = await peer.open(actor, command);

    expect(again.toJson(), first.toJson());
    expect(await count('SELECT COUNT(*) FROM table_orders'), orders);
    expect(await count('SELECT COUNT(*) FROM activity_logs'), logs);
    expect(broadcasts, hasLength(1));
    await expectLater(
        host.open(
            actor,
            OpenTableCommand(
                idempotencyKey: command.idempotencyKey,
                tableGid: seed.tableGids[2],
                guestCount: 4)),
        _refused(TableErrorCode.idempotencyKeyReused));
  });

  test('the same key twice at the same moment, x30: one order, equal replies',
      () async {
    for (var i = 0; i < 30; i++) {
      final command = OpenTableCommand(
          idempotencyKey: k(), tableGid: seed.tableGids[2], guestCount: 1);
      final [a, b] = await Future.wait(
          [host.open(actor, command), peer.open(actor, command)]);
      expect(a.toJson(), b.toJson(), reason: 'round $i');
      await host.cancel(actor,
          CancelOrderCommand(idempotencyKey: k(), orderGid: a.orderGid!));
    }
  });

  test('a refused command is not stored: its key works once the cause is gone',
      () async {
    final blocker = await open(3);
    final command = OpenTableCommand(
        idempotencyKey: k(), tableGid: seed.tableGids[3], guestCount: 1);
    await expectLater(host.open(actor, command),
        _refused(TableErrorCode.transitionRejected));
    await host.cancel(
        actor, CancelOrderCommand(idempotencyKey: k(), orderGid: blocker.gid));

    expect((await host.open(actor, command)).orderGid, isNotNull);
  });

  test('discount, tax, notes and bill request reach the order', () async {
    final order = await open(0, products: [0]);

    await host.setDiscount(
        actor,
        SetOrderDiscountCommand(
            idempotencyKey: k(), orderGid: order.gid, type: 'percent', value: 10));
    await host.setTax(
        actor,
        SetOrderTaxCommand(
            idempotencyKey: k(), orderGid: order.gid, enabled: true));
    await host.setItemNotes(
        actor,
        SetItemNotesCommand(
            idempotencyKey: k(),
            orderGid: order.gid,
            itemGid: order.items.single.gid,
            notes: 'بلا بصل'));
    final result = await host.requestBill(
        actor, RequestBillCommand(idempotencyKey: k(), orderGid: order.gid));

    final view = result.orders.single;
    expect((view.discountType, view.discountValue), ('percent', 10));
    expect((view.subtotal, view.discount, view.total), (20, 2, 18));
    expect(view.taxEnabled, isTrue);
    expect(view.items.single.notes, 'بلا بصل');
    expect(view.status, 'bill_requested');
    expect(result.tables.single.status, 'occupied');
  });

  test('a note for an item of another order is refused', () async {
    final a = await open(0, products: [0]);
    final b = await open(1, products: [1]);

    await expectLater(
        host.setItemNotes(
            actor,
            SetItemNotesCommand(
                idempotencyKey: k(),
                orderGid: a.gid,
                itemGid: b.items.single.gid,
                notes: 'x')),
        _refused(TableErrorCode.notFound));
  });

  test('full transfer moves the order and reports both tables', () async {
    final order = await open(0, products: [0, 1]);

    final result = await host.transfer(
        actor,
        TransferOrderCommand(
            idempotencyKey: k(),
            orderGid: order.gid,
            toTableGid: seed.tableGids[5]));

    expect(result.orderGid, order.gid);
    expect(result.orders.single.tableGid, seed.tableGids[5]);
    expect({for (final t in result.tables) t.gid: t.status},
        {seed.tableGids[0]: 'available', seed.tableGids[5]: 'occupied'});
  });

  test('partial transfer splits a quantity; a stale one is refused', () async {
    final order = await open(0, products: [0, 1]);
    final [first, _] = order.items;
    TransferOrderCommand move(double quantity) => TransferOrderCommand(
        idempotencyKey: k(),
        orderGid: order.gid,
        toTableGid: seed.tableGids[4],
        itemQuantities: {first.gid: quantity});

    final result = await host.transfer(actor, move(1));

    final target = result.orders.singleWhere((o) => o.gid == result.orderGid);
    final source = result.orders.singleWhere((o) => o.gid == order.gid);
    expect(target.items.single.quantity, 1);
    expect(target.items.single.gid, isNot(first.gid));
    expect((source.total, target.total), (40, 10));
    expect(await tableStatus(4), 'occupied');
    await expectLater(host.transfer(actor, move(2)),
        _refused(TableErrorCode.orderChanged));
    await expectLater(host.transfer(actor, move(0)),
        _refused(TableErrorCode.validationFailed));
  });

  test('partial transfer after a merge: two rows of one product, two prices',
      () async {
    final source = await open(0, products: [0]);
    final target = await open(1, products: [0]);
    await db.addOrUpdateTableOrderItem(
        orderId: target.id,
        productId: seed.productIds[0],
        quantity: 1,
        unitPrice: 7);

    final result = await host.transfer(
        actor,
        TransferOrderCommand(
            idempotencyKey: k(),
            orderGid: source.gid,
            toTableGid: seed.tableGids[1],
            itemQuantities: {source.items.single.gid: 1}));

    final after = result.orders.singleWhere((o) => o.gid == target.gid);
    expect({for (final i in after.items) i.unitPrice: i.quantity},
        {10.0: 3.0, 7.0: 1.0});
  });

  test('a partial transfer never opens an order on an out-of-service table',
      () async {
    final order = await open(0, products: [0]);
    await host.setStatus(
        actor,
        SetTableStatusCommand(
            idempotencyKey: k(),
            tableGid: seed.tableGids[5],
            status: 'out_of_service'));

    await expectLater(
        host.transfer(
            actor,
            TransferOrderCommand(
                idempotencyKey: k(),
                orderGid: order.gid,
                toTableGid: seed.tableGids[5],
                itemQuantities: {order.items.single.gid: 1})),
        _refused(TableErrorCode.transitionRejected));
    expect(await tableStatus(5), 'out_of_service');
  });

  test("an old 'cleaning' table can be made available again", () async {
    await db.updateTableStatus(seed.tableIds[5], 'cleaning');
    final result = await host.setStatus(
        actor,
        SetTableStatusCommand(
            idempotencyKey: k(),
            tableGid: seed.tableGids[5],
            status: 'available'));
    expect(result.tables.single.status, 'available');
  });

  test('merge carries items and the discount plan', () async {
    final source = await open(0, products: [0]);
    final target = await open(1, products: [1]);
    await host.setDiscount(
        actor,
        SetOrderDiscountCommand(
            idempotencyKey: k(), orderGid: source.gid, type: 'percent', value: 10));

    final result = await host.merge(
        actor,
        MergeOrdersCommand(
            idempotencyKey: k(),
            orderGid: source.gid,
            targetOrderGid: target.gid));

    expect(result.orderGid, target.gid);
    expect(result.mergeDiscount!.sourceHadDiscount, isTrue);
    final merged = result.orders.singleWhere((o) => o.gid == target.gid);
    expect(merged.items, hasLength(2));
    expect(merged.total, 45);
    expect(result.orders.singleWhere((o) => o.gid == source.gid).status,
        'closed');
    expect(await tableStatus(0), 'available');
  });

  test('merge A into B against B into A, x50: one wins, none deadlocks',
      () async {
    for (var i = 0; i < 50; i++) {
      final a = await open(0, products: [0]);
      final b = await open(1, products: [1]);
      Future<Object> attempt(
          TableCommandService s, String from, String to) async {
        try {
          return await s.merge(
              actor,
              MergeOrdersCommand(
                  idempotencyKey: k(), orderGid: from, targetOrderGid: to));
        } on TableApiException catch (e) {
          return e.code;
        }
      }

      final results = await Future.wait(
          [attempt(host, a.gid, b.gid), attempt(peer, b.gid, a.gid)]);

      expect(results.whereType<TableCommandResult>(), hasLength(1),
          reason: 'round $i: $results');
      expect(results, contains(TableErrorCode.transitionRejected),
          reason: 'round $i');
      final live = (await host.live(actor)).orders;
      expect(live.single.total, 50, reason: 'round $i');
      await host.cancel(actor,
          CancelOrderCommand(idempotencyKey: k(), orderGid: live.single.gid));
    }
  });

  test('while a payment is pending no item, price or table may change',
      () async {
    final order = await open(0, products: [0]);
    final free = await open(1, products: [1]);
    final session = TableSessionService(db);
    final held = await session.reservePayment(orderId: order.id, amount: 20);
    final busy = _refused(TableErrorCode.paymentInProgress);

    await expectLater(
        host.close(
            actor, CloseOrderCommand(idempotencyKey: k(), orderGid: order.gid)),
        busy);
    await expectLater(
        host.cancel(actor,
            CancelOrderCommand(idempotencyKey: k(), orderGid: order.gid)),
        busy);
    await expectLater(
        host.discardEmptyOrder(actor,
            DiscardEmptyOrderCommand(idempotencyKey: k(), orderGid: order.gid)),
        busy);
    await expectLater(
        host.setDiscount(
            actor,
            SetOrderDiscountCommand(
                idempotencyKey: k(),
                orderGid: order.gid,
                type: 'amount',
                value: 1)),
        busy);
    await expectLater(
        host.setTax(
            actor,
            SetOrderTaxCommand(
                idempotencyKey: k(), orderGid: order.gid, enabled: true)),
        busy);
    await expectLater(
        host.transfer(
            actor,
            TransferOrderCommand(
                idempotencyKey: k(),
                orderGid: order.gid,
                toTableGid: seed.tableGids[5])),
        busy);
    // The pending payment is on the TARGET here.
    await expectLater(
        host.transfer(
            actor,
            TransferOrderCommand(
                idempotencyKey: k(),
                orderGid: free.gid,
                toTableGid: seed.tableGids[0],
                itemQuantities: {free.items.single.gid: 1})),
        busy);
    await expectLater(
        host.merge(
            actor,
            MergeOrdersCommand(
                idempotencyKey: k(),
                orderGid: free.gid,
                targetOrderGid: order.gid)),
        busy);
    await expectLater(
        db.addOrUpdateTableOrderItem(
            orderId: order.id,
            productId: seed.productIds[2],
            quantity: 1,
            unitPrice: 2),
        throwsStateError);
    expect(await session.amountDue(order.id), 0);
    await session.releaseReservation(reservationId: held, reason: 'test');
  });

  test('close needs full payment; a paid table then takes a new order',
      () async {
    final order = await open(0, products: [0]);
    await expectLater(
        host.close(
            actor, CloseOrderCommand(idempotencyKey: k(), orderGid: order.gid)),
        _refused(TableErrorCode.transitionRejected));
    await TableSessionService(db)
        .recordPayment(orderId: order.id, invoiceId: invoice, amount: 20);

    final next = await host.open(
        actor,
        OpenTableCommand(
            idempotencyKey: k(),
            tableGid: seed.tableGids[0],
            guestCount: 1,
            onPaidTable: true));

    expect(next.orderGid, isNot(order.gid));
    final old = next.orders.singleWhere((o) => o.gid == order.gid);
    expect(old.status, 'closed');
    expect(old.payments.single.status, TablePaymentStatus.settled);
    expect(old.payments.single.invoiceNumber, 'CMD-1');
    await expectLater(
        host.close(
            actor, CloseOrderCommand(idempotencyKey: k(), orderGid: order.gid)),
        _refused(TableErrorCode.transitionRejected));
  });

  test('discard frees the table, but not once the kitchen has a ticket',
      () async {
    final draft = await open(0, products: [0]);
    final result = await host.discardEmptyOrder(actor,
        DiscardEmptyOrderCommand(idempotencyKey: k(), orderGid: draft.gid));
    expect(result.orders.single.status, 'cancelled');
    expect(result.orders.single.items, isEmpty);
    expect(result.tables.single.status, 'available');

    final sent = await open(0, products: [0]);
    await db.createWorkOrder(
        orderNumber: 'WO-CMD-${engine.name}',
        tableOrderId: sent.id,
        items: [
          WorkOrderItemData(
              productId: seed.productIds[0], productName: 'x', quantity: 2)
        ]);
    await expectLater(
        host.discardEmptyOrder(actor,
            DiscardEmptyOrderCommand(idempotencyKey: k(), orderGid: sent.gid)),
        _refused(TableErrorCode.transitionRejected));
    final view = (await host.live(actor)).orders.single;
    expect(view.kitchenSent.single.quantity, 2);
  });

  test('live lists the live orders, plus a closed one only when asked',
      () async {
    final gone = await open(0);
    final kept = await open(1, products: [0]);
    await host.cancel(
        actor, CancelOrderCommand(idempotencyKey: k(), orderGid: gone.gid));

    final plain = await host.live(actor);
    final asked = await host.live(actor, alsoOrderGids: [gone.gid]);

    expect(plain.orders.map((o) => o.gid), [kept.gid]);
    expect(plain.tables.map((t) => t.gid), containsAll(seed.tableGids));
    expect(plain.sections.single.gid, RestaurantSeed.sectionGid);
    expect({for (final o in asked.orders) o.gid: o.status},
        {gone.gid: 'cancelled', kept.gid: 'open'});
  });

  test('an unknown gid is table_target_not_found', () async {
    await expectLater(
        host.close(actor,
            CloseOrderCommand(idempotencyKey: k(), orderGid: 'no-such-order')),
        _refused(TableErrorCode.notFound));
  });

  test('two shares are held together: one split wins, the sum never passes '
      'the due', () async {
    final order = await open(0, products: [0]);
    final session = TableSessionService(db);
    Future<Object?> split(AppDatabase on) async {
      try {
        await TableSessionService(on).reservePayments(
          orderId: order.id,
          parts: [
            (amount: 10, splitLabel: 'ضيف 1', paymentGid: null),
            (amount: 10, splitLabel: 'ضيف 2', paymentGid: null),
          ],
        );
        return null;
      } catch (e) {
        return e;
      }
    }

    final errors = await Future.wait([split(db), split(other)]);

    expect(errors.nonNulls.single, isA<TableTransitionException>());
    final pending = await session.pendingReservations(order.id);
    expect(pending.map((p) => p.amount), [10, 10]);
    for (final p in pending) {
      await session.releaseReservation(reservationId: p.id, reason: 'test');
    }

    await expectLater(
        session.reservePayments(orderId: order.id, parts: [
          (amount: 15, splitLabel: 'ضيف 1', paymentGid: null),
          (amount: 6, splitLabel: 'ضيف 2', paymentGid: null),
        ]),
        throwsA(isA<TableTransitionException>()));
    expect(await session.pendingReservations(order.id), isEmpty);
    expect(await session.amountDue(order.id), 20);
  });

  test('backfill fills only the missing gids', () async {
    await db.customStatement("UPDATE restaurant_tables SET global_id = NULL "
        "WHERE id = ${seed.tableIds[5]}");

    expect(await backfillTableGlobalIds(db), 1);
    expect(await backfillTableGlobalIds(db), 0);

    final gids = [
      for (final t in await db.select(db.restaurantTables).get()) t.globalId,
    ];
    expect(gids, containsAll(seed.tableGids.take(5)));
    expect(gids.last, matches(RegExp(r'^[0-9a-f-]{36}$')));
    // The seed's gid is what the other tests address this table by.
    await db.customStatement("UPDATE restaurant_tables SET global_id = "
        "'${seed.tableGids[5]}' WHERE id = ${seed.tableIds[5]}");
  });
}

void main() {
  bindTableFleetEnvironment();
  group('SQLite', () => _suite(FleetEngine.sqlite));
  group('PostgreSQL', () => _suite(FleetEngine.postgres),
      skip: pgFleetSkip);
}
