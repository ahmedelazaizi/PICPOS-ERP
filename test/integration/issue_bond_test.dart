// v200 — issue voucher («سند إخراج»): InventoryService.createIssueBond.
//
// stock goes out at the warehouse's average cost, a balanced journal entry
// books the cost (Dr inventory shrinkage / Cr inventory), the stock guard
// blocks over-issue, and a location of another warehouse is rejected — all of
// it atomically.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/services/inventory_service.dart';

class _StubSettingsRepo implements ISettingsRepository {
  @override
  Future<String?> getSetting(String key) async => null;
  @override
  noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late AppDatabase db;
  late InventoryService service;
  late int wh;
  late int wh2;
  late int productId;

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.syncDefaultAccounts();
    service = InventoryService(db, _StubSettingsRepo());
    wh = (await db.getDefaultWarehouse())!.id;
    wh2 = await db.insertWarehouse(WarehousesCompanion.insert(name: 'Other'));
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'ISS-1', name: 'Issued', costPrice: const Value(0),
      trackInventory: const Value(true),
    ));
    // 10 units @ 10 by an adding bond: average cost 10, GL carries 100.
    await service.createAddingBond(
      warehouseId: wh,
      items: [InventoryBondItemsCompanion.insert(
          bondId: 0, productId: productId, quantity: 10, unitCost: const Value(10))],
    );
  });
  tearDown(() => db.close());

  Future<double> stock(int warehouse) async =>
      (await (db.select(db.inventoryBalances)
                ..where((b) =>
                    b.productId.equals(productId) &
                    b.warehouseId.equals(warehouse)))
              .getSingleOrNull())
          ?.quantity ??
      0;

  Future<int> issue(double qty, {int? warehouse, int? locationId}) =>
      service.createIssueBond(
        warehouseId: warehouse ?? wh,
        locationId: locationId,
        notes: 'تالف',
        items: [InventoryBondItemsCompanion.insert(
            bondId: 0, productId: productId, quantity: qty)],
      );

  Future<List<JournalEntryLine>> linesOf(int bondId) async {
    final entry = await (db.select(db.journalEntries)
          ..where((e) => e.referenceType.equals('inventory_bond') &
              e.referenceId.equals(bondId) &
              e.description.like('%إخراج%')))
        .getSingle();
    return (db.select(db.journalEntryLines)
          ..where((l) => l.entryId.equals(entry.id)))
        .get();
  }

  test('stock goes out, bond is type out with the negative quantity at cost',
      () async {
    final bondId = await issue(4);
    expect(await stock(wh), 6);
    final bond = await (db.select(db.inventoryBonds)
          ..where((b) => b.id.equals(bondId)))
        .getSingle();
    expect(bond.type, 'out');
    expect(bond.warehouseId, wh);
    final line = (await db.getInventoryBondItems(bondId)).single;
    expect(line.quantity, -4);
    expect(line.unitCost, closeTo(10, 0.0001),
        reason: 'cost out = the warehouse average cost');
    final move = await (db.select(db.stockMovements)
          ..where((m) => m.movementType.equals('bond_out')))
        .getSingle();
    expect(move.quantity, -4);
    expect(move.unitCost, closeTo(10, 0.0001));
    expect(move.warehouseId, wh);
  });

  test('either sign of the entered quantity issues the same amount', () async {
    await issue(-3);
    expect(await stock(wh), 7);
  });

  test('journal entry: Dr shrinkage / Cr inventory for the cost issued',
      () async {
    final bondId = await issue(4);
    final inventory = (await db.getAccountByPurpose('inventory'))!;
    final shrinkage = (await db.getAccountByPurpose('inventory_shrinkage'))!;
    final lines = await linesOf(bondId);
    expect(lines, hasLength(2));
    final credit = lines.singleWhere((l) => l.accountId == inventory.id);
    final debit = lines.singleWhere((l) => l.accountId == shrinkage.id);
    expect(credit.credit, closeTo(40, 0.0001));
    expect(credit.debit, 0);
    expect(debit.debit, closeTo(40, 0.0001));
    expect(debit.credit, 0);
  });

  test('stock guard: more than the warehouse holds is refused, nothing written',
      () async {
    await expectLater(issue(10.5), throwsStateError);
    expect(await stock(wh), 10);
    expect(await db.getInventoryBondsByType('out'), isEmpty);
    final out = await (db.select(db.stockMovements)
          ..where((m) => m.movementType.equals('bond_out')))
        .get();
    expect(out, isEmpty);
  });

  test('the guard holds even when negative sales are allowed', () async {
    await db.setSetting('enable_negative_sales', 'true');
    await expectLater(issue(11), throwsStateError);
    expect(await stock(wh), 10);
  });

  test('a warehouse that holds none of the item cannot issue', () async {
    await expectLater(issue(1, warehouse: wh2), throwsStateError);
    expect(await stock(wh2), 0);
  });

  test('a location of another warehouse is rejected before anything moves',
      () async {
    final foreign = await db.saveWarehouseLocation(warehouseId: wh2, binCode: 'F-1');
    await expectLater(issue(2, locationId: foreign), throwsStateError);
    expect(await stock(wh), 10);
    expect(await db.getInventoryBondsByType('out'), isEmpty);
  });

  test('with bins disabled the location is stored and stamped only', () async {
    final loc = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'A-01');
    final bondId = await issue(3, locationId: loc);
    final bond = await (db.select(db.inventoryBonds)
          ..where((b) => b.id.equals(bondId)))
        .getSingle();
    expect(bond.fromLocationId, loc);
    expect((await db.getInventoryBondItems(bondId)).single.locationId, loc);
    final stamped = (await db.customSelect(
            "SELECT location_id FROM stock_movements WHERE movement_type = 'bond_out'")
        .getSingle()).data['location_id'];
    expect(stamped, loc);
    expect(await db.locationStockQuantity(productId, wh, loc), 0);
  });

  test('with bins enabled the issue comes out of the named bin', () async {
    final loc = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'A-01');
    await db.enableWarehouseBins();
    final defaultBin = (await db.locationsForWarehouse(wh))
        .singleWhere((r) => r['is_default'] == 1)['id'] as int;
    await db.moveStockBetweenBins(fromLocationId: defaultBin, toLocationId: loc,
        productId: productId, quantity: 4);

    await issue(3, locationId: loc);
    expect(await db.locationStockQuantity(productId, wh, loc), 1);
    expect(await db.locationStockQuantity(productId, wh, defaultBin), 6);
    expect(await stock(wh), 7);
    expect(await db.warehouseBinDiscrepancies(), isEmpty);

    // The bin only holds 1 left — the warehouse (7) could cover 2, the bin can't.
    await expectLater(issue(2, locationId: loc), throwsStateError);
    expect(await stock(wh), 7);
    expect(await db.locationStockQuantity(productId, wh, loc), 1);
  });

  test('an unmapped shrinkage account rolls the whole voucher back', () async {
    await (db.delete(db.accountMappings)
          ..where((m) => m.purpose.equals('inventory_shrinkage') &
              m.costCenterId.isNull()))
        .go();
    final fallback = (await db.getAccountByCode('6216'))!;
    await (db.update(db.accounts)..where((a) => a.id.equals(fallback.id)))
        .write(const AccountsCompanion(code: Value('X-SHRINK')));
    expect(await db.getAccountByPurpose('inventory_shrinkage'), isNull,
        reason: 'precondition: the resolver finds no shrinkage account');

    await expectLater(issue(2), throwsStateError);
    expect(await stock(wh), 10, reason: 'stock movement rolled back');
    expect(await db.getInventoryBondsByType('out'), isEmpty);
    final out = await (db.select(db.stockMovements)
          ..where((m) => m.movementType.equals('bond_out')))
        .get();
    expect(out, isEmpty);
  });

  test('createAddingBond takes an optional location: stored, stamped, validated',
      () async {
    final loc = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'IN-1');
    final bondId = await service.createAddingBond(
      warehouseId: wh,
      locationId: loc,
      items: [InventoryBondItemsCompanion.insert(
          bondId: 0, productId: productId, quantity: 5, unitCost: const Value(10))],
    );
    final bond = await (db.select(db.inventoryBonds)
          ..where((b) => b.id.equals(bondId)))
        .getSingle();
    expect(bond.toLocationId, loc);
    expect((await db.getInventoryBondItems(bondId)).single.locationId, loc);
    expect(await stock(wh), 15);

    final foreign = await db.saveWarehouseLocation(warehouseId: wh2, binCode: 'F-2');
    await expectLater(
      service.createAddingBond(
        warehouseId: wh,
        locationId: foreign,
        items: [InventoryBondItemsCompanion.insert(
            bondId: 0, productId: productId, quantity: 1, unitCost: const Value(10))],
      ),
      throwsStateError,
    );
    expect(await stock(wh), 15);
  });

  test('createAddingBond with bins enabled books the received stock into the bin',
      () async {
    final loc = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'IN-2');
    await db.enableWarehouseBins();
    await service.createAddingBond(
      warehouseId: wh,
      locationId: loc,
      items: [InventoryBondItemsCompanion.insert(
          bondId: 0, productId: productId, quantity: 5, unitCost: const Value(10))],
    );
    expect(await db.locationStockQuantity(productId, wh, loc), 5);
    expect(await stock(wh), 15);
    expect(await db.warehouseBinDiscrepancies(), isEmpty);
  });
}
