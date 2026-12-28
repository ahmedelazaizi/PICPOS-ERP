// The live sessions both table screens show: lines and where each one stands in
// the kitchen, the amounts, and the tickets, read without writing anything.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/line_config.dart';
import 'package:picpos_erp/domain/models/order_cart_rows.dart';
import 'package:picpos_erp/services/table_kitchen_dispatch.dart';
import 'package:picpos_erp/services/table_session_reader.dart';
import 'package:picpos_erp/services/table_session_service.dart';

import '../support/fleet_harness.dart' show RestaurantSeed;

void main() {
  late AppDatabase db;
  late RestaurantSeed seed;
  late TableSessionService session;
  late TableSessionReader reader;
  var number = 0;

  setUp(() async {
    db = AppDatabase.forTesting();
    seed = await RestaurantSeed.apply(db);
    session = TableSessionService(db);
    reader = TableSessionReader(db, session, TableKitchenDispatch(db));
  });
  tearDown(() => db.close());

  Future<void> add(int order, int dish, double quantity) =>
      db.addOrUpdateTableOrderItem(
          orderId: order,
          productId: seed.productIds[dish],
          quantity: quantity,
          unitPrice: RestaurantSeed.prices[dish]);

  Future<int> open(int table, Map<int, double> dishes, {int guests = 3}) async {
    final id = await session.openTable(
        tableId: seed.tableIds[table],
        guestCount: guests,
        userId: null,
        userName: 't');
    for (final e in dishes.entries) {
      await add(id, e.key, e.value);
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
          productName: 'dish ${e.key}',
          quantity: e.value));
    }
  }

  test('each line says how much of it reached the kitchen and where it stands',
      () async {
    final order = await open(0, {0: 3, 1: 1, 2: 2});
    await ticket(order, {0: 2}, status: 'ready');
    await ticket(order, {1: 1}, status: 'preparing');

    final s = (await reader.read())[seed.tableIds[0]]!;

    expect(s.lines.map((l) => (l.quantity, l.sentQuantity, l.state)), [
      (3.0, 2.0, KitchenLineState.ready),
      (1.0, 1.0, KitchenLineState.preparing),
      (2.0, 0.0, KitchenLineState.fresh),
    ]);
    expect(s.lines.first.partlySent, isTrue);
    expect(s.lines.first.name, 'Fleet dish 0');
    expect((s.guestCount, s.total, s.paid, s.due), (3, 49.0, 0.0, 49.0));
    expect(s.tickets.map((t) => t.status), ['preparing', 'ready']);
  });

  test('an item on two tickets stands where the slower one is; cancel and '
      'dropped tickets say nothing', () async {
    final order = await open(0, {0: 3});
    await ticket(order, {0: 2}, status: 'served');
    await ticket(order, {0: 2});
    await ticket(order, {0: 1}, prefix: kKitchenCancelPrefix, status: 'served');
    await ticket(order, {1: 9}, status: 'cancelled');

    final s = (await reader.read())[seed.tableIds[0]]!;
    final dish = kitchenLineKey(seed.productIds[0]);
    expect(s.sent, {dish: 3.0});
    expect(s.states, {dish: KitchenLineState.sent});
    expect(s.tickets.where((t) => t.isCancel), hasLength(1));
  });

  test('a part payment: what is left, and that it is a part', () async {
    final order = await open(1, {0: 3});
    await (db.update(db.tableOrders)..where((o) => o.id.equals(order)))
        .write(const TableOrdersCompanion(paidAmount: Value(10)));
    final s = (await reader.read())[seed.tableIds[1]]!;
    expect((s.total, s.paid, s.due, s.partlyPaid), (30.0, 10.0, 20.0, true));
  });

  test('the discount is in the total, as the collection takes it', () async {
    final order = await open(1, {0: 3});
    await session.setOrderDiscount(
        orderId: order, type: 'percent', value: 10, userId: null, userName: 't');
    final s = (await reader.read())[seed.tableIds[1]]!;
    expect((s.subtotal, s.discount, s.total), (30.0, 3.0, 27.0));
    expect(s.total, await session.amountDue(order));
  });

  test('closed orders are gone, and the stream follows every change', () async {
    final order = await open(2, {0: 1});
    final totals = <double?>[];
    final sub = reader
        .watch()
        .listen((m) => totals.add(m[seed.tableIds[2]]?.total));
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 150));

    await settle();
    await add(order, 0, 1);
    await settle();
    await session.cancelOrder(
        tableId: seed.tableIds[2], userId: null, userName: 't');
    await settle();
    await sub.cancel();

    expect(totals.first, 10.0);
    expect(totals, contains(20.0));
    expect(totals.last, isNull);
  });
}
