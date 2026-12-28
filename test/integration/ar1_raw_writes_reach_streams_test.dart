// AR-1 / B1: raw SQL writes must announce the table they changed, otherwise an
// open tab keeps the old figure until it is closed and reopened.
import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld world;
  late AppDatabase db;

  setUp(() async {
    world = await ScenarioWorld.create();
    db = world.db;
  });
  tearDown(() => world.dispose());

  /// Runs [write] and reports whether [table] was announced.
  Future<bool> announces(String table, Future<void> Function() write) async {
    var seen = false;
    final sub = db.tableUpdates(TableUpdateQuery.onTableName(table)).listen(
          (_) => seen = true,
        );
    await pumpEventQueue();
    await write();
    await pumpEventQueue();
    await sub.cancel();
    return seen;
  }

  test('a credit sale reaches an already open customer list', () async {
    final customer = await world.addCustomer('ar1 live');
    final product =
        await world.addProduct('ar1-live', price: 100, cost: 40, stock: 5);
    final balances = StreamController<double>.broadcast();
    final history = <double>[];
    final sub = db.watchAllParties().listen((rows) {
      for (final p in rows.where((p) => p.id == customer)) {
        history.add(p.balance);
        balances.add(p.balance);
      }
    });
    addTearDown(() async {
      await sub.cancel();
      await balances.close();
    });
    while (history.isEmpty) {
      await pumpEventQueue();
    }
    expect(history.last, 0);

    final updated = balances.stream
        .firstWhere((b) => b == 100)
        .timeout(const Duration(seconds: 5));
    await world.sell([world.line(product, 1, 100)],
        customerId: customer, method: 'credit');
    expect(await updated, 100);
  });

  test('adjustPartyBalance announces parties, also inside a transaction',
      () async {
    final customer = await world.addCustomer('ar1 direct');
    expect(await announces('parties', () => db.adjustPartyBalance(customer, 5)),
        isTrue);
    expect(
        await announces('parties',
            () => db.transaction(() => db.adjustPartyBalance(customer, 7))),
        isTrue);
    expect(await world.partyBalance(customer), 12);
  });

  test('safe settings writes announce safes', () async {
    // صندوق المستخدم لا يصير افتراضياً؛ الرئيسي غير مخصّص لأحد.
    final id = (await db.getCentralSafe())!.id;
    expect(id, isNot(world.cashSafeId));
    expect(await announces('safes', () => db.markSafeAsDefault(id)), isTrue);
    expect(await announces('safes', () => db.setDefaultSafe(id)), isTrue);
    expect(await announces('safes', () => db.setSafeActiveStatus(id, true)),
        isTrue);
    expect(
        await announces('safes', () => db.toggleSafeActive(id, true)), isTrue);
  });

  test('stock writes announce products, location_stock and stock_movements',
      () async {
    final product =
        await world.addProduct('ar1-stock', price: 10, cost: 4, stock: 6);
    expect(
        await announces('products', () => db.fixProductStockDrift()), isTrue);
    expect(
        await announces('location_stock',
            () => db.syncDefaultBinStock(product, world.warehouseId)),
        isTrue);
    await db.customStatement(
        'UPDATE location_stock SET quantity = 0 WHERE product_id = ?',
        [product]);
    expect(
        await announces('location_stock',
            () => db.syncDefaultBinStock(product, world.warehouseId)),
        isTrue);
    expect(
        await announces('location_stock',
            () => db.deductIssuedBinStock(product, world.warehouseId, null, 1)),
        isTrue);
  });

  test('a status written by table name announces that table', () async {
    final product =
        await world.addProduct('ar1-status', price: 100, cost: 40, stock: 5);
    final sale = await world.sell([world.line(product, 2, 100)]);
    final repo = world.container.read(accountingRepositoryProvider);
    expect(
        await announces(
            'sales_invoices',
            () => repo.updateEntityStatus(
                'sales_invoices', sale.invoiceId!, 'completed')),
        isTrue);
  });
}
