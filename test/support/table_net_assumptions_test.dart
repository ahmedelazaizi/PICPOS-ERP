// The three د-0 assumptions of the tables-over-the-network design, each pinned
// to what the tree does TODAY (findings in the header of table_wire.dart).
// Since batch د-1 every writer mints `global_id` itself (no trigger does).
//   PostgreSQL half: PG_TEST_DSN=...@127.0.0.1:55432/picpos_qa_<suite>
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart';
import 'package:picpos_erp/services/table_booking_service.dart';
import 'package:picpos_erp/services/table_session_service.dart';
import 'package:picpos_erp/services/tables_net/table_wire.dart';

import '../pg_e2e/pg_world.dart' show freshPg;
import 'fleet_harness.dart';

class _ProbeSession extends TableSessionService {
  _ProbeSession(super.db);
  final calls = <String>[];

  @override
  Future<int> reservePayment({
    required int orderId,
    required double amount,
    String? splitLabel,
    int? userId,
    String? userName,
  }) async {
    calls.add('reserve $orderId $amount');
    return 77;
  }
}

/// Books a table, opens an order through the production writers and returns, per
/// replicated table, the `global_id` / `last_modified_at` of its rows.
Future<Map<String, List<(Object?, Object?)>>> _writeAndReadStamps(
    AppDatabase db) async {
  final product = await db.insertProduct(
      ProductsCompanion.insert(code: 'GID-1', name: 'gid probe'));
  final table = await db.createTable(name: 'GID-T1');
  await TableBookingService(db).book(
      TableBookingDraft(
          tableId: table,
          guestName: 'probe',
          guestCount: 2,
          startsAt: DateTime.now().add(const Duration(hours: 1)),
          durationMin: 90),
      userId: 1,
      userName: 'probe');
  final session = TableSessionService(db);
  final order = await session.openTable(
      tableId: table, guestCount: 2, userId: 1, userName: 'probe');
  await db.addOrUpdateTableOrderItem(
      orderId: order, productId: product, quantity: 1, unitPrice: 5);
  await session.reservePayment(orderId: order, amount: 1);
  await db.createWorkOrder(
    orderNumber: 'GID-WO-1',
    tableOrderId: order,
    items: [
      WorkOrderItemData(
          productId: product, productName: 'gid probe', quantity: 1),
    ],
  );
  return {
    for (final name in kTableNetTables)
      name: [
        for (final r in await db
            .customSelect('SELECT global_id, last_modified_at FROM $name')
            .get())
          (r.data['global_id'], r.data['last_modified_at']),
      ],
  };
}

void _expectStampedWithGid(Map<String, List<(Object?, Object?)>> stamps) {
  for (final name in kTableNetTables) {
    expect(stamps[name], isNotEmpty, reason: name);
    for (final (gid, modified) in stamps[name]!) {
      expect(gid, isA<String>(), reason: '$name.global_id');
      expect(modified, isNotNull, reason: '$name.last_modified_at');
    }
  }
}

void main() {
  setUpAll(bindTableFleetEnvironment);

  test('1: the service provider reaches the checkout coordinator; the kitchen '
      'dispatch provider is a separate writer', () async {
    final db = AppDatabase.forTesting();
    final probe = _ProbeSession(db);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      tableSessionServiceProvider.overrideWithValue(probe),
    ]);
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    final outcome = await container
        .read(tableCheckoutCoordinatorProvider)
        .settleFull(orderId: 3, amount: 9, postInvoice: () async => null);

    expect(probe.calls, ['reserve 3 9.0']);
    expect(outcome.invoiceId, isNull);
    expect(container.read(tableKitchenDispatchProvider),
        isNot(same(container.read(tableSessionServiceProvider))));
  });

  group('2: the writers of the replicated tables mint global_id', () {
    test('SQLite', () async {
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      _expectStampedWithGid(await _writeAndReadStamps(db));
    });

    test('PostgreSQL', () async {
      final db = await freshPg();
      _expectStampedWithGid(await _writeAndReadStamps(db));
    }, skip: pgFleetSkip);
  });

  test('one pending reservation per order: a second part is refused, so the '
      'contract reserves all parts of one invoice together', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final product = await db.insertProduct(
        ProductsCompanion.insert(code: 'RSV-1', name: 'reserve probe'));
    final table = await db.createTable(name: 'RSV-T1');
    final session = TableSessionService(db);
    final order = await session.openTable(
        tableId: table, guestCount: 2, userId: 1, userName: 'probe');
    await db.addOrUpdateTableOrderItem(
        orderId: order, productId: product, quantity: 1, unitPrice: 10);

    await session.reservePayment(orderId: order, amount: 5);

    await expectLater(session.reservePayment(orderId: order, amount: 5),
        throwsA(isA<TableTransitionException>()));
  });

  test("3: saleType 'table' reaches the main in a branch device's POST "
      '/api/sales payload', () async {
    final t = await TableFleet.start();
    addTearDown(t.dispose);
    final device = t.fleet.cashier;
    await t.fleet.use(device);
    final container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(device.db)]);
    addTearDown(container.dispose);
    final product = (await device.db.select(device.db.products).get())
        .firstWhere((p) => p.globalId == t.seed.productGids.first);

    final result =
        await container.read(salesRepositoryProvider).completeSalesTransaction(
              SaleRequest(
                items: [
                  CartItemEntity(
                    productId: product.id,
                    productName: product.name,
                    productCode: product.code,
                    quantity: 1,
                    unitPrice: product.salePrice,
                  ),
                ],
                warehouseId:
                    (await device.db.select(device.db.warehouses).get())
                        .first
                        .id,
                branchId: t.fleet.branch1,
                userId: t.fleet.userIds['cashier']!,
                paymentMethod: 'cash',
                paidAmount: product.salePrice,
                cashAmount: product.salePrice,
                cashOutsideDrawer: true, // no shift is opened in this fleet
                taxEnabled: false,
                saleType: kTableSaleType,
              ),
            );

    final posted = t.faults.requests('POST', '/api/sales');
    expect(posted, hasLength(1), reason: '${result.errorMessage}');
    expect(posted.single.json['saleType'], kTableSaleType);
    await t.fleet.settle();
  });
}
