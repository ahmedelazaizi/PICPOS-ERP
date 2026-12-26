// Races between two writers of the main's tables, through the real
// `TableSessionService` / `TablesDao`, on SQLite and on PostgreSQL.
//
// PostgreSQL uses TWO connections (two executors), so nothing in Dart
// serialises them: only the row locks do.
//   PG half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>, run with -j 1.
@Timeout(Duration(minutes: 5))
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/table_session_service.dart';

import '../pg_e2e/pg_world.dart' show extraPg, rawPg;
import '../support/fleet_harness.dart';

const _live = ['open', 'bill_requested'];

/// Runs both at once; each side yields its error or `null`.
Future<List<Object?>> _race(
    Future<Object?> Function() a, Future<Object?> Function() b) {
  Future<Object?> outcome(Future<Object?> Function() run) async {
    try {
      await run();
      return null;
    } catch (e) {
      return e;
    }
  }

  return Future.wait([outcome(a), outcome(b)]);
}

void _races(FleetEngine engine) {
  late AppDatabase a, b;
  late TableSessionService sa, sb;
  late RestaurantSeed seed;
  late int invoice;

  setUpAll(() async {
    if (engine == FleetEngine.postgres) {
      final admin = await rawPg();
      await admin.execute('DROP SCHEMA public CASCADE');
      await admin.execute('CREATE SCHEMA public');
      await admin.close();
      a = extraPg();
      await a.customSelect('SELECT 1').get();
      b = extraPg();
      await b.customSelect('SELECT 1').get();
    } else {
      a = b = AppDatabase.forTesting();
    }
    sa = TableSessionService(a);
    sb = TableSessionService(b);
    seed = await RestaurantSeed.apply(a);
    final warehouse = await a
        .into(a.warehouses)
        .insert(WarehousesCompanion.insert(name: 'races'));
    final role =
        await a.into(a.roles).insert(RolesCompanion.insert(name: 'races'));
    final user = await a.createUser(
        username: 'races', password: 'pw', displayName: 'r', roleId: role);
    invoice = await a.into(a.salesInvoices).insert(
        SalesInvoicesCompanion.insert(
            invoiceNumber: 'RACES-1',
            warehouseId: warehouse,
            userId: user,
            invoiceDate: DateTime.now()));
  });

  tearDownAll(() async {
    await a.close();
    if (!identical(a, b)) await b.close();
  });

  Future<int> open(TableSessionService s, int table) => s.openTable(
      tableId: table, guestCount: 2, userId: null, userName: 'race');

  Future<void> add(AppDatabase db, int order, int product) =>
      db.addOrUpdateTableOrderItem(
          orderId: order,
          productId: seed.productIds[product],
          quantity: 1,
          unitPrice: RestaurantSeed.prices[product]);

  Future<List<TableOrder>> liveOn(List<int> tables) =>
      (a.select(a.tableOrders)
            ..where((o) => o.tableId.isIn(tables) & o.status.isIn(_live)))
          .get();

  Future<void> reset(List<int> tables) async {
    await (a.update(a.tableOrders)
          ..where((o) => o.tableId.isIn(tables) & o.status.isIn(_live)))
        .write(const TableOrdersCompanion(status: Value('cancelled')));
    for (final t in tables) {
      await a.updateTableStatus(t, 'available');
    }
  }

  test('two devices open one table, x200: always one live order', () async {
    final table = seed.tableIds[0];
    var doubled = 0;
    final strange = <Object>[];
    for (var i = 0; i < 200; i++) {
      final errors = await _race(() => open(sa, table), () => open(sb, table));
      if ((await liveOn([table])).length != 1) doubled++;
      strange.addAll(errors.nonNulls.where((e) => e is! TableTransitionException));
      await reset([table]);
    }
    expect(doubled, 0, reason: 'rounds that left two live orders');
    expect(strange, isEmpty);
  });

  test('close against add, x50: a closed order never carries an unpaid item',
      () async {
    final table = seed.tableIds[1];
    var unpaid = 0;
    for (var i = 0; i < 50; i++) {
      final order = await open(sa, table);
      await add(a, order, 0);
      await sa.recordPayment(orderId: order, invoiceId: invoice, amount: 10);

      final errors = await _race(
        () => sa.closeTable(tableId: table, userId: null, userName: 'race'),
        () => add(b, order, 1),
      );

      final row = await (a.select(a.tableOrders)
            ..where((o) => o.id.equals(order)))
          .getSingle();
      final total = (await sa.totalsFor(order)).total;
      if (row.status == 'closed' && total > row.paidAmount) unpaid++;
      expect(errors.nonNulls, hasLength(1),
          reason: 'one side must lose: $errors');
      await reset([table]);
    }
    expect(unpaid, 0, reason: 'orders closed with an uncollected item');
  });

  test('merge 3 into 4 against 4 into 3, x50: one wins, no deadlock, no item '
      'lost', () async {
    final [t3, t4] = seed.tableIds.sublist(2, 4);
    for (var i = 0; i < 50; i++) {
      await add(a, await open(sa, t3), 0);
      await add(a, await open(sa, t4), 1);

      final errors = await _race(
        () => sa.mergeOrders(
            sourceTableId: t3, targetTableId: t4, userId: null, userName: 'r'),
        () => sb.mergeOrders(
            sourceTableId: t4, targetTableId: t3, userId: null, userName: 'r'),
      );

      expect(errors.nonNulls, hasLength(1), reason: 'round $i: $errors');
      expect(errors.nonNulls.single, isA<TableTransitionException>(),
          reason: 'round $i');
      final live = await liveOn([t3, t4]);
      expect(live, hasLength(1), reason: 'round $i');
      expect(live.single.total, 25, reason: 'round $i');
      await reset([t3, t4]);
    }
  });

  test('one reservation released twice at once gives the money back once',
      () async {
    final table = seed.tableIds[4];
    for (var i = 0; i < 20; i++) {
      final order = await open(sa, table);
      await add(a, order, 0);
      await sa.recordPayment(orderId: order, invoiceId: invoice, amount: 4);
      final held = await sa.reservePayment(orderId: order, amount: 3);

      await _race(
        () => sa.releaseReservation(reservationId: held, reason: 'a'),
        () => sb.releaseReservation(reservationId: held, reason: 'b'),
      );

      expect(await sa.amountDue(order), 6, reason: 'round $i');
      await reset([table]);
    }
  });

  test("moving an order whose bill was requested leaves its table 'occupied'",
      () async {
    final [from, to] = seed.tableIds.sublist(4, 6);
    final order = await open(sa, from);
    await sa.requestBill(orderId: order, userId: null, userName: 'r');

    await sa.transferOrder(
        fromTableId: from, toTableId: to, userId: null, userName: 'r');

    final target = await (a.select(a.restaurantTables)
          ..where((t) => t.id.equals(to)))
        .getSingle();
    expect(target.status, 'occupied');
    await reset([from, to]);
  });

  test('a table left behind with an empty order opens again with one order',
      () async {
    // Leaving the table screen with an empty cart only flips the status.
    final table = seed.tableIds[0];
    await open(sa, table);
    await a.updateTableStatus(table, 'available');

    await open(sa, table);

    expect(await liveOn([table]), hasLength(1));
    await reset([table]);
  });
}

void main() {
  bindTableFleetEnvironment();
  group('SQLite', () => _races(FleetEngine.sqlite));
  group('PostgreSQL', () => _races(FleetEngine.postgres),
      skip: pgFleetSkip);
}
