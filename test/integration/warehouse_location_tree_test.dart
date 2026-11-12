// v200 — storage-location tree (owner decision Q12: zone ← aisle ← rack ← bin),
// codes unique per warehouse, deactivate/delete rules, product assignments.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  late AppDatabase db;
  late int wh;
  late int wh2;

  setUp(() async {
    db = AppDatabase.forTesting();
    wh = (await db.getDefaultWarehouse())!.id;
    wh2 = await db.insertWarehouse(WarehousesCompanion.insert(name: 'Second'));
  });
  tearDown(() => db.close());

  Future<int> loc(String code, {int? parent, String? type, int? warehouse}) =>
      db.saveWarehouseLocation(
        warehouseId: warehouse ?? wh,
        binCode: code,
        parentId: parent,
        locationType: type,
      );

  Future<int> product(String code) => db.insertProduct(
      ProductsCompanion.insert(code: code, name: 'P $code'));

  group('tree structure', () {
    test('locationTree nests zone > aisle > rack > bin with depths', () async {
      final zone = await loc('Z1', type: 'zone');
      final aisle = await loc('Z1-A', parent: zone, type: 'aisle');
      final rack = await loc('Z1-A-R1', parent: aisle, type: 'rack');
      final bin = await loc('Z1-A-R1-B1', parent: rack, type: 'bin');
      await loc('Z2', type: 'zone');

      final tree = await db.locationTree(wh);
      // DEFAULT is a root of its own, shown first.
      expect(tree.first.isDefault, isTrue);
      final z1 = tree.singleWhere((n) => n.code == 'Z1');
      expect(z1.depth, 1);
      expect(z1.children.single.id, aisle);
      expect(z1.children.single.depth, 2);
      expect(z1.children.single.children.single.id, rack);
      final leaf = z1.children.single.children.single.children.single;
      expect(leaf.id, bin);
      expect(leaf.depth, 4);
      expect(leaf.children, isEmpty);
      expect(tree.map((n) => n.code), containsAll(['DEFAULT', 'Z1', 'Z2']));
    });

    test('a saved location keeps name, notes, parent and type', () async {
      final zone = await loc('ZN', type: 'zone');
      final id = await db.saveWarehouseLocation(
        warehouseId: wh, binCode: ' A-01 ', name: 'رف الأجهزة',
        notes: 'قرب الباب', parentId: zone, locationType: 'rack',
      );
      final row = (await db.locationsForWarehouse(wh))
          .singleWhere((r) => r['id'] == id);
      expect(row['bin_code'], 'A-01');
      expect(row['name'], 'رف الأجهزة');
      expect(row['notes'], 'قرب الباب');
      expect(row['parent_id'], zone);
      expect(row['location_type'], 'rack');
    });

    test('a parent from another warehouse is rejected', () async {
      final foreign = await loc('F1', warehouse: wh2, type: 'zone');
      await expectLater(loc('X1', parent: foreign), throwsStateError);
    });

    test('DEFAULT and bins cannot be parents; unknown type is rejected', () async {
      final defaultId = (await db.locationsForWarehouse(wh))
          .singleWhere((r) => r['is_default'] == 1)['id'] as int;
      await expectLater(loc('UNDER-DEFAULT', parent: defaultId), throwsStateError);
      final bin = await loc('B-LEAF', type: 'bin');
      await expectLater(loc('UNDER-BIN', parent: bin), throwsStateError);
      await expectLater(loc('BAD-TYPE', type: 'shelf'), throwsArgumentError);
    });

    test('depth is capped at $kMaxWarehouseLocationDepth', () async {
      int? parent;
      for (var i = 1; i <= kMaxWarehouseLocationDepth; i++) {
        parent = await loc('D$i', parent: parent, type: 'zone');
      }
      await expectLater(
          loc('TOO-DEEP', parent: parent, type: 'zone'), throwsStateError);
    });

    test('moving a subtree is depth-checked with its own height', () async {
      int? parent;
      for (var i = 1; i <= kMaxWarehouseLocationDepth - 1; i++) {
        parent = await loc('C$i', parent: parent, type: 'zone');
      }
      final head = await loc('SUB-HEAD', type: 'zone');
      await loc('SUB-CHILD', parent: head, type: 'zone');
      // Under the depth-5 node the 2-level subtree would reach depth 7.
      await expectLater(
        db.editWarehouseLocation(
            locationId: head, binCode: 'SUB-HEAD', parentId: Value(parent)),
        throwsStateError,
      );
    });
  });

  group('cycle prevention', () {
    test('a location cannot be its own parent', () async {
      final a = await loc('CY-A', type: 'zone');
      await expectLater(
        db.editWarehouseLocation(
            locationId: a, binCode: 'CY-A', parentId: Value(a)),
        throwsStateError,
      );
    });

    test('a location cannot move under its own descendant', () async {
      final a = await loc('CY1', type: 'zone');
      final b = await loc('CY2', parent: a, type: 'aisle');
      final c = await loc('CY3', parent: b, type: 'rack');
      await expectLater(
        db.editWarehouseLocation(
            locationId: a, binCode: 'CY1', parentId: Value(c)),
        throwsStateError,
      );
      final row = (await db.locationsForWarehouse(wh))
          .singleWhere((r) => r['id'] == a);
      expect(row['parent_id'], isNull, reason: 'the rejected edit changed nothing');
    });

    test('a legal re-parent works and edit without parent keeps it', () async {
      final a = await loc('RP1', type: 'zone');
      final b = await loc('RP2', type: 'zone');
      final c = await loc('RP3', parent: a, type: 'aisle');
      await db.editWarehouseLocation(
          locationId: c, binCode: 'RP3', parentId: Value(b));
      await db.editWarehouseLocation(
          locationId: c, binCode: 'RP3-renamed', name: const Value('اسم'));
      final row = (await db.locationsForWarehouse(wh))
          .singleWhere((r) => r['id'] == c);
      expect(row['parent_id'], b);
      expect(row['bin_code'], 'RP3-renamed');
      expect(row['name'], 'اسم');
    });
  });

  group('codes', () {
    test('unique within a warehouse, case-insensitively', () async {
      await loc('A-01');
      await expectLater(loc('a-01'), throwsStateError);
      await expectLater(loc('DEFAULT'), throwsStateError);
    });

    test('the same code is fine in another warehouse', () async {
      final first = await loc('SHARED');
      final second = await loc('SHARED', warehouse: wh2);
      expect(first, isNot(second));
    });

    test('edit rejects a code another location already uses', () async {
      await loc('E-1');
      final other = await loc('E-2');
      await expectLater(
        db.editWarehouseLocation(locationId: other, binCode: 'e-1'),
        throwsStateError,
      );
    });

    test('resolveLocationByCode trims, ignores case and is warehouse-scoped',
        () async {
      final id = await loc('R-9');
      expect((await db.resolveLocationByCode(wh, '  r-9 '))!['id'], id);
      expect(await db.resolveLocationByCode(wh2, 'R-9'), isNull);
      expect(await db.resolveLocationByCode(wh, 'NOPE'), isNull);
      expect((await db.resolveLocationByCode(wh, 'default'))!['is_default'], 1);
    });

    test('a deleted location frees its code', () async {
      final id = await loc('REUSE');
      await db.deleteWarehouseLocation(id);
      expect(await db.resolveLocationByCode(wh, 'REUSE'), isNull);
      await loc('REUSE'); // does not throw
    });
  });

  group('assertLocationInWarehouse / listing', () {
    test('null is "no location"; wrong warehouse, deleted and inactive reject',
        () async {
      expect(await db.assertLocationInWarehouse(null, wh), isNull);
      final id = await loc('OK-1');
      expect((await db.assertLocationInWarehouse(id, wh))!['id'], id);
      await expectLater(db.assertLocationInWarehouse(id, wh2), throwsStateError);
      await expectLater(db.assertLocationInWarehouse(99999, wh), throwsStateError);
      await db.deactivateWarehouseLocation(id);
      await expectLater(db.assertLocationInWarehouse(id, wh), throwsStateError);
      expect((await db.assertLocationInWarehouse(id, wh, requireActive: false))!['id'], id);
    });

    test('locationsForWarehouse(activeOnly) hides inactive ones', () async {
      final keep = await loc('KEEP');
      final gone = await loc('GONE');
      await db.deactivateWarehouseLocation(gone);
      final all = (await db.locationsForWarehouse(wh)).map((r) => r['id']);
      final active =
          (await db.locationsForWarehouse(wh, activeOnly: true)).map((r) => r['id']);
      expect(all, containsAll([keep, gone]));
      expect(active, contains(keep));
      expect(active, isNot(contains(gone)));
    });

    test('an active child of a hidden parent is promoted to a root', () async {
      final zone = await loc('HZ', type: 'zone');
      final child = await loc('HZ-1', parent: zone, type: 'bin');
      // Parent can only be deactivated without active children; force the
      // state a sync could produce.
      await db.customStatement(
          'UPDATE warehouse_locations SET is_active = 0 WHERE id = ?', [zone]);
      final tree = await db.locationTree(wh, activeOnly: true);
      expect(tree.any((n) => n.id == child && n.depth == 1), isTrue);
    });
  });

  group('deactivate / delete rules', () {
    test('deactivate is refused while active sub-locations exist', () async {
      final zone = await loc('DZ', type: 'zone');
      final child = await loc('DZ-1', parent: zone, type: 'bin');
      await expectLater(db.deactivateWarehouseLocation(zone), throwsStateError);
      await db.deactivateWarehouseLocation(child);
      await db.deactivateWarehouseLocation(zone); // now allowed
      final row = (await db.locationsForWarehouse(wh)).singleWhere((r) => r['id'] == zone);
      expect(row['is_active'], 0);
    });

    test('reactivating needs an active parent', () async {
      final zone = await loc('AZ', type: 'zone');
      final child = await loc('AZ-1', parent: zone, type: 'bin');
      await db.deactivateWarehouseLocation(child);
      await db.deactivateWarehouseLocation(zone);
      await expectLater(db.activateWarehouseLocation(child), throwsStateError);
      await db.activateWarehouseLocation(zone);
      await db.activateWarehouseLocation(child);
      final row = (await db.locationsForWarehouse(wh)).singleWhere((r) => r['id'] == child);
      expect(row['is_active'], 1);
    });

    test('delete is refused for DEFAULT, children, stock and assignments',
        () async {
      final defaultId = (await db.locationsForWarehouse(wh))
          .singleWhere((r) => r['is_default'] == 1)['id'] as int;
      await expectLater(db.deleteWarehouseLocation(defaultId), throwsStateError);

      final zone = await loc('XZ', type: 'zone');
      await loc('XZ-1', parent: zone, type: 'bin');
      await expectLater(db.deleteWarehouseLocation(zone), throwsStateError);

      final assigned = await loc('ASSIGNED');
      final p = await product('DEL-P');
      await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: assigned);
      await expectLater(db.deleteWarehouseLocation(assigned), throwsStateError);
      await db.unassignProductLocation(
          productId: p, warehouseId: wh, locationId: assigned);
      await db.deleteWarehouseLocation(assigned); // now fine
      expect((await db.locationsForWarehouse(wh)).any((r) => r['id'] == assigned),
          isFalse);

      final stocked = await loc('STOCKED');
      await db.adjustStock(productId: p, warehouseId: wh, quantity: 5, type: 'purchase');
      await db.enableWarehouseBins();
      final defaultBin = defaultId;
      await db.moveStockBetweenBins(fromLocationId: defaultBin,
          toLocationId: stocked, productId: p, quantity: 2);
      await expectLater(db.deleteWarehouseLocation(stocked), throwsStateError);
      await expectLater(db.deactivateWarehouseLocation(stocked), throwsStateError);
    });
  });

  group('product locations', () {
    test('several locations per product and warehouse, one primary', () async {
      final p = await product('MULTI');
      final a = await loc('PL-A');
      final b = await loc('PL-B');
      await db.assignProductLocation(productId: p, warehouseId: wh, locationId: a);
      await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: b, isPrimary: false);
      var rows = await db.productLocations(p);
      expect(rows.map((r) => r['bin_code']), ['PL-A', 'PL-B']);
      expect(rows.where((r) => r['is_primary'] == 1).single['location_id'], a);

      // Making B primary demotes A.
      await db.assignProductLocation(productId: p, warehouseId: wh, locationId: b);
      rows = await db.productLocations(p, warehouseId: wh);
      expect(rows.where((r) => r['is_primary'] == 1).single['location_id'], b);
      expect((await db.primaryLocations(wh))[p]!['bin_code'], 'PL-B');
    });

    test('the first assignment becomes primary even when not asked', () async {
      final p = await product('FIRST');
      final a = await loc('FIRST-A');
      await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: a, isPrimary: false);
      expect((await db.primaryLocations(wh))[p]!['location_id'], a);
    });

    test('assign is idempotent and revives a removed assignment', () async {
      final p = await product('IDEM');
      final a = await loc('IDEM-A');
      final first = await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: a);
      expect(await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: a), first);
      await db.unassignProductLocation(
          productId: p, warehouseId: wh, locationId: a);
      expect(await db.productLocations(p), isEmpty);
      expect(await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: a), first);
      expect(await db.productLocations(p), hasLength(1));
    });

    test('unassigning the primary promotes the remaining assignment', () async {
      final p = await product('PROMO');
      final a = await loc('PROMO-A');
      final b = await loc('PROMO-B');
      await db.assignProductLocation(productId: p, warehouseId: wh, locationId: a);
      await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: b, isPrimary: false);
      await db.unassignProductLocation(
          productId: p, warehouseId: wh, locationId: a);
      expect((await db.primaryLocations(wh))[p]!['location_id'], b);
    });

    test('a location of another warehouse or DEFAULT cannot be assigned',
        () async {
      final p = await product('BAD');
      final foreign = await loc('FOREIGN', warehouse: wh2);
      final defaultId = (await db.locationsForWarehouse(wh))
          .singleWhere((r) => r['is_default'] == 1)['id'] as int;
      await expectLater(
          db.assignProductLocation(
              productId: p, warehouseId: wh, locationId: foreign),
          throwsStateError);
      await expectLater(
          db.assignProductLocation(
              productId: p, warehouseId: wh, locationId: defaultId),
          throwsStateError);
      expect(await db.productLocations(p), isEmpty);
    });

    test('a row is written with sync columns (global id + stamp)', () async {
      final p = await product('SYNC');
      final a = await loc('SYNC-A');
      final id = await db.assignProductLocation(
          productId: p, warehouseId: wh, locationId: a);
      final row = (await db.customSelect(
              'SELECT global_id, last_modified_at, row_version, deleted_at '
              'FROM product_locations WHERE id = ?',
              variables: [Variable<int>(id)]).getSingle())
          .data;
      expect(row['global_id'], isNotNull);
      expect(row['last_modified_at'], isNotNull);
      expect(row['deleted_at'], isNull);
    });
  });
}
