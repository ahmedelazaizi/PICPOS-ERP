// The live snapshot reads totals and kitchen quantities for every table at once
// (`totalsForOrders`, `sentQuantitiesOf`): the same answers as one by one.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_service.dart';

import '../support/fleet_harness.dart' show RestaurantSeed;

void main() {
  late AppDatabase db;
  late RestaurantSeed seed;
  late TableSessionService session;
  late TableKitchenDispatch kitchen;
  var number = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    seed = await RestaurantSeed.apply(db);
    session = TableSessionService(db);
    kitchen = TableKitchenDispatch(db);
  });
  tearDown(() => db.close());

  Future<int> order(int table, Map<int, double> dishes) async {
    final id = await session.openTable(
        tableId: seed.tableIds[table],
        guestCount: 1,
        userId: null,
        userName: 't',
        taxRate: 0.16);
    for (final e in dishes.entries) {
      await db.addOrUpdateTableOrderItem(
          orderId: id,
          productId: seed.productIds[e.key],
          quantity: e.value,
          unitPrice: RestaurantSeed.prices[e.key]);
    }
    return id;
  }

  Future<void> ticket(int order, Map<int, double> dishes,
      {String prefix = 'KT', String status = 'pending'}) async {
    final id = await db.into(db.workOrders).insert(WorkOrdersCompanion.insert(
        orderNumber: '$prefix-${++number}',
        tableOrderId: Value(order),
        status: Value(status)));
    for (final e in dishes.entries) {
      await db.into(db.workOrderItems).insert(WorkOrderItemsCompanion.insert(
          workOrderId: id,
          productId: seed.productIds[e.key],
          productName: 'dish',
          quantity: e.value));
    }
  }

  test('sent quantities: merged orders, cancel tickets and tickets the kitchen '
      'dropped, for several orders at once', () async {
    final a = await order(0, {0: 2});
    final b = await order(1, {1: 1});
    final c = await order(2, {1: 3});
    final d = await order(3, {2: 1});
    await ticket(a, {0: 2});
    await ticket(a, {0: 1}, prefix: kKitchenCancelPrefix);
    await ticket(a, {2: 9}, status: 'cancelled');
    await ticket(b, {0: 1, 1: 1});
    await ticket(c, {1: 3});
    await ticket(d, {2: 1});
    // c was merged into b, and b into a.
    for (final (from, into) in [(c, b), (b, a)]) {
      await (db.update(db.tableOrders)..where((o) => o.id.equals(from)))
          .write(TableOrdersCompanion(mergedToId: Value(into)));
    }

    final [p0, p1, p2, _] = seed.productIds;
    final sent = await kitchen.sentQuantitiesOf([a, b, d]);

    expect(sent, {
      a: {p0: 2.0, p1: 4.0},
      b: {p0: 1.0, p1: 4.0},
      d: {p2: 1.0},
    });
    expect(await kitchen.sentQuantities(a), sent[a]);
    expect(await kitchen.sentQuantitiesOf(const []), isEmpty);
  });

  test('totals of several orders are the totals of each', () async {
    final ids = [
      await order(0, {0: 2, 1: 1}),
      await order(1, {3: 1}),
      await order(2, const {}),
    ];
    await session.setOrderDiscount(
        orderId: ids[0], type: 'percent', value: 10, userId: null, userName: 't');

    final all =
        await session.totalsForOrders(await db.select(db.tableOrders).get());

    expect([for (final id in ids) all[id]!.total], [31.5, 3, 0]);
    for (final id in ids) {
      expect('${all[id]}', '${await session.totalsFor(id)}');
    }
  });
}
