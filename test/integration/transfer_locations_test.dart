// v200 — warehouse-to-warehouse transfer with from/to storage locations.
//
// * a location must belong to its own warehouse (and be active) — rejected
//   with nothing written;
// * bins disabled: the ids are still stored on the document and stamped on
//   both stock movements, warehouse stock moves as before;
// * bins enabled: bin stock is deducted from the source location and booked
//   into the destination location, warehouse totals and the DEFAULT bins stay
//   reconciled.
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
  late int src;
  late int dst;
  late int productId;
  late int srcA; // location in the source warehouse
  late int dstB; // location in the destination warehouse

  setUp(() async {
    db = AppDatabase.forTesting();
    src = (await db.getDefaultWarehouse())!.id;
    dst = await db.insertWarehouse(WarehousesCompanion.insert(name: 'Dest'));
    productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'TL-1', name: 'Located', costPrice: const Value(30),
      trackInventory: const Value(true),
    ));
    await db.adjustStock(
        productId: productId, warehouseId: src, quantity: 10, type: 'purchase');
    srcA = await db.saveWarehouseLocation(warehouseId: src, binCode: 'A-01');
    dstB = await db.saveWarehouseLocation(warehouseId: dst, binCode: 'B-01');
  });
  tearDown(() => db.close());

  Future<double> stock(int wh) async =>
      (await (db.select(db.inventoryBalances)
                ..where((b) =>
                    b.productId.equals(productId) & b.warehouseId.equals(wh)))
              .getSingleOrNull())
          ?.quantity ??
      0;

  Future<double> binQty(int wh, int locationId) =>
      db.locationStockQuantity(productId, wh, locationId);

  Future<int> defaultBin(int wh) async => (await db.locationsForWarehouse(wh))
      .singleWhere((r) => r['is_default'] == 1)['id'] as int;

  Future<int> transfer({int? from, int? to, double qty = 3, List<Map<String, dynamic>>? items}) =>
      db.transferStock(
        fromWarehouseId: src,
        toWarehouseId: dst,
        items: items ?? [{'productId': productId, 'quantity': qty}],
        fromLocationId: from,
        toLocationId: to,
      );

  Future<List<StockMovement>> movements(String type, int bondId) =>
      (db.select(db.stockMovements)
            ..where((m) =>
                m.movementType.equals(type) & m.referenceId.equals(bondId)))
          .get();

  Future<int> locationOf(StockMovement m) async => ((await db.customSelect(
              'SELECT location_id FROM stock_movements WHERE id = ?',
              variables: [Variable<int>(m.id)]).getSingle())
          .data['location_id'] as num)
      .toInt();

  group('validation', () {
    test('a source location from another warehouse is rejected, nothing written',
        () async {
      await expectLater(transfer(from: dstB), throwsStateError);
      expect(await stock(src), 10);
      expect(await stock(dst), 0);
      expect(await db.select(db.inventoryBonds).get(), isEmpty);
    });

    test('a destination location from another warehouse is rejected', () async {
      await expectLater(transfer(to: srcA), throwsStateError);
      expect(await stock(src), 10);
      expect(await db.select(db.inventoryBonds).get(), isEmpty);
    });

    test('an inactive or unknown location is rejected', () async {
      await db.deactivateWarehouseLocation(dstB);
      await expectLater(transfer(to: dstB), throwsStateError);
      await expectLater(transfer(from: 987654), throwsStateError);
      expect(await stock(src), 10);
    });

    test('a per-line source override is validated too', () async {
      await expectLater(
        transfer(items: [
          {'productId': productId, 'quantity': 1.0, 'locationId': dstB},
        ]),
        throwsStateError,
      );
      expect(await stock(src), 10);
    });
  });

  group('bins disabled (default): locations are document data', () {
    test('ids are stored on the bond and its lines; both legs are stamped',
        () async {
      final bondId = await transfer(from: srcA, to: dstB);
      expect(await stock(src), 7);
      expect(await stock(dst), 3);

      final bond = await (db.select(db.inventoryBonds)
            ..where((b) => b.id.equals(bondId)))
          .getSingle();
      expect(bond.fromLocationId, srcA);
      expect(bond.toLocationId, dstB);
      final line = (await db.getInventoryBondItems(bondId)).single;
      expect(line.locationId, srcA);

      final out = (await movements('transfer_out', bondId)).single;
      final inn = (await movements('transfer_in', bondId)).single;
      expect(await locationOf(out), srcA);
      expect(await locationOf(inn), dstB);
    });

    test('bin tables are not touched for the named locations', () async {
      await transfer(from: srcA, to: dstB);
      expect(await binQty(src, srcA), 0);
      expect(await binQty(dst, dstB), 0);
    });

    test('without locations nothing changes: null ids, default stamps', () async {
      final bondId = await transfer();
      final bond = await (db.select(db.inventoryBonds)
            ..where((b) => b.id.equals(bondId)))
          .getSingle();
      expect(bond.fromLocationId, isNull);
      expect(bond.toLocationId, isNull);
      expect(await locationOf((await movements('transfer_out', bondId)).single),
          await defaultBin(src));
      expect(await stock(src), 7);
    });

    test('the transfer journal entries are still posted', () async {
      final bondId = await transfer(from: srcA, to: dstB);
      final entries = await (db.select(db.journalEntries)
            ..where((e) => e.referenceId.equals(bondId) &
                e.referenceType.isIn(
                    ['inventory_transfer_out', 'inventory_transfer_in'])))
          .get();
      expect(entries, hasLength(2));
    });
  });

  group('bins enabled: bin stock follows the locations', () {
    Future<void> stockSourceBin(double qty) async {
      await db.enableWarehouseBins();
      await db.moveStockBetweenBins(
          fromLocationId: await defaultBin(src),
          toLocationId: srcA, productId: productId, quantity: qty);
    }

    test('deducts the source bin and books the destination bin', () async {
      await stockSourceBin(4);
      expect(await binQty(src, srcA), 4);
      expect(await binQty(src, await defaultBin(src)), 6);

      final bondId = await transfer(from: srcA, to: dstB, qty: 3);

      expect(await stock(src), 7);
      expect(await stock(dst), 3);
      expect(await binQty(src, srcA), 1, reason: 'A-01 gave 3 of its 4');
      expect(await binQty(src, await defaultBin(src)), 6,
          reason: 'DEFAULT is untouched');
      expect(await binQty(dst, dstB), 3);
      expect(await binQty(dst, await defaultBin(dst)), 0);
      expect(await db.warehouseBinDiscrepancies(), isEmpty);
      expect(await locationOf((await movements('transfer_out', bondId)).single),
          srcA);
      expect(await locationOf((await movements('transfer_in', bondId)).single),
          dstB);
    });

    test('a source bin that cannot cover the quantity aborts everything',
        () async {
      await stockSourceBin(4);
      await expectLater(transfer(from: srcA, qty: 5), throwsStateError);
      expect(await stock(src), 10);
      expect(await stock(dst), 0);
      expect(await binQty(src, srcA), 4);
      expect(await db.select(db.inventoryBonds).get(), isEmpty);
    });

    test('from DEFAULT only drains the DEFAULT bin', () async {
      await stockSourceBin(4);
      await transfer(from: await defaultBin(src), qty: 6);
      expect(await binQty(src, await defaultBin(src)), 0);
      expect(await binQty(src, srcA), 4);
      expect(await stock(src), 4);
      expect(await db.warehouseBinDiscrepancies(), isEmpty);
    });

    test('to DEFAULT (or no destination bin) lands in the destination DEFAULT',
        () async {
      await stockSourceBin(4);
      await transfer(from: srcA, to: await defaultBin(dst), qty: 2);
      expect(await binQty(dst, await defaultBin(dst)), 2);
      expect(await db.warehouseBinDiscrepancies(), isEmpty);
    });

    test('a per-line source override moves that line from its own bin',
        () async {
      await stockSourceBin(4);
      await transfer(
        to: dstB,
        items: [
          {'productId': productId, 'quantity': 2.0, 'locationId': srcA},
        ],
      );
      expect(await binQty(src, srcA), 2);
      expect(await binQty(dst, dstB), 2);
    });

    test('an expiry lot travels with the stock into the destination bin',
        () async {
      await db.insertBatch(ProductBatchesCompanion.insert(
        productId: productId, warehouseId: src, batchNumber: 'LOT-1',
        expiryDate: DateTime.now().add(const Duration(days: 60)),
        quantity: const Value(10),
      ));
      await db.enableWarehouseBins();
      // The lot's 10 units sit in DEFAULT; move 2 of them into A-01.
      final lot = (await db.getProductBatches(productId)).single;
      await db.moveStockBetweenBins(
          fromLocationId: await defaultBin(src), toLocationId: srcA,
          productId: productId, batchId: lot.id, quantity: 2);
      expect(await db.warehouseBinDiscrepancies(), isEmpty);
      await transfer(from: srcA, to: dstB, qty: 2);
      expect(await db.warehouseBinDiscrepancies(), isEmpty);
      final destLot = (await db.getProductBatches(productId))
          .singleWhere((l) => l.warehouseId == dst);
      expect(destLot.batchNumber, 'LOT-1');
      final inDestBin = (await db.customSelect(
              'SELECT batch_id, quantity FROM location_stock '
              'WHERE location_id = ?',
              variables: [Variable<int>(dstB)]).getSingle())
          .data;
      expect(inDestBin['batch_id'], destLot.id);
      expect(inDestBin['quantity'], 2);
    });
  });

  test('InventoryService.transferStock passes the locations through', () async {
    final bondId = await InventoryService(db, _StubSettingsRepo()).transferStock(
      fromWarehouseId: src,
      toWarehouseId: dst,
      items: [{'productId': productId, 'quantity': 2.0}],
      fromLocationId: srcA,
      toLocationId: dstB,
    );
    final bond = await (db.select(db.inventoryBonds)
          ..where((b) => b.id.equals(bondId)))
        .getSingle();
    expect(bond.fromLocationId, srcA);
    expect(bond.toLocationId, dstB);
    expect(await stock(dst), 2);
  });
}
