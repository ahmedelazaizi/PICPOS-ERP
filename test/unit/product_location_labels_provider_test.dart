// P4 — product_location_labels_provider: ONE joined query per warehouse,
// primary first, per-location quantity from location_stock, «بدون موقع» for
// products without a (non-default) location; plus the local save semantics.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/test_connection_marker.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/inventory_picpos/providers/product_location_labels_provider.dart';

class _Recorder extends QueryInterceptor {
  final selects = <String>[];

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    selects.add(statement);
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  late AppDatabase db;
  late _Recorder recorder;
  late ProviderContainer container;
  late int wh;
  late int wh2;
  late int p1, p2, p3;
  late int zone, bin1, bin2, other;

  Future<void> stock(int product, int warehouse, int loc, double q,
      {int? batch}) => db.customStatement(
    'INSERT INTO location_stock (product_id, warehouse_id, location_id, '
    'batch_id, quantity) VALUES (?, ?, ?, ?, ?)',
    [product, warehouse, loc, batch, q],
  );

  setUp(() async {
    recorder = _Recorder();
    db = AppDatabase.withExecutor(
      markTestExecutor(NativeDatabase.memory().interceptWith(recorder)),
    );
    wh = (await db.getDefaultWarehouse())!.id;
    wh2 = await db.insertWarehouse(WarehousesCompanion.insert(name: 'Second'));
    p1 = await db.insertProduct(ProductsCompanion.insert(code: 'P1', name: 'one'));
    p2 = await db.insertProduct(ProductsCompanion.insert(code: 'P2', name: 'two'));
    p3 = await db.insertProduct(ProductsCompanion.insert(code: 'P3', name: 'three'));
    zone = await db.saveWarehouseLocation(
        warehouseId: wh, binCode: 'ZZ', name: 'منطقة', locationType: 'zone');
    bin1 = await db.saveWarehouseLocation(
        warehouseId: wh, binCode: 'A-01', name: 'رف', parentId: zone);
    bin2 = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'B-02');
    other = await db.saveWarehouseLocation(warehouseId: wh2, binCode: 'O-1');
    container = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('primary first, +N entries, quantities summed per location (lots)', () async {
    await db.assignProductLocation(
        productId: p1, warehouseId: wh, locationId: bin1, isPrimary: false);
    await db.assignProductLocation(
        productId: p1, warehouseId: wh, locationId: bin2, isPrimary: true);
    await stock(p1, wh, bin1, 3);
    final batchId = await db.into(db.productBatches).insert(
      ProductBatchesCompanion.insert(
        productId: p1,
        warehouseId: wh,
        batchNumber: 'L1',
        expiryDate: DateTime(2030),
        quantity: const Value(4.5),
      ),
    );
    await stock(p1, wh, bin1, 4.5, batch: batchId);
    await stock(p1, wh, bin2, 1);

    recorder.selects.clear();
    final map = await container.read(productLocationLabelsProvider(wh).future);

    final label = map[p1]!;
    expect(label.entries.map((e) => e.code), ['B-02', 'A-01']);
    expect(label.primary!.code, 'B-02');
    expect(label.extraCount, 1);
    expect(label.entries.first.isPrimary, isTrue);
    expect(label.entries.last.isPrimary, isFalse);
    expect(label.entries.last.name, 'رف');
    expect(label.entries.last.quantity, 7.5);
    expect(label.entries.first.quantity, 1);
    // ONE query for the whole warehouse (no N+1).
    expect(recorder.selects, hasLength(1));
    expect(recorder.selects.single, contains('product_locations'));
  });

  test('products without a location are absent (→ «بدون موقع»)', () async {
    await db.assignProductLocation(
        productId: p1, warehouseId: wh, locationId: bin1);
    final map = await container.read(productLocationLabelsProvider(wh).future);
    expect(map.keys, [p1]);
    expect(map[p2] ?? LocationLabel.none, same(LocationLabel.none));
    expect(LocationLabel.none.hasLocation, isFalse);
    expect(LocationLabel.none.primary, isNull);
    expect(LocationLabel.none.extraCount, 0);
  });

  test('other warehouses, unassigned and deleted locations are excluded', () async {
    await db.assignProductLocation(
        productId: p1, warehouseId: wh, locationId: bin1);
    await db.assignProductLocation(
        productId: p1, warehouseId: wh2, locationId: other);
    await db.assignProductLocation(
        productId: p2, warehouseId: wh, locationId: bin2);
    await db.unassignProductLocation(
        productId: p2, warehouseId: wh, locationId: bin2);

    final map = await container.read(productLocationLabelsProvider(wh).future);
    expect(map.keys, [p1]);
    expect(map[p1]!.entries.single.code, 'A-01');
    final other2 = await container.read(productLocationLabelsProvider(wh2).future);
    expect(other2[p1]!.entries.single.code, 'O-1');
  });

  test('the DEFAULT bin never counts as a location', () async {
    final def = (await db.locationsForWarehouse(wh))
        .firstWhere((r) => r['is_default'] == 1);
    await db.customStatement(
      'INSERT INTO product_locations (product_id, warehouse_id, location_id, '
      'is_primary) VALUES (?, ?, ?, 1)',
      [p3, wh, def['id']],
    );
    final map = await container.read(productLocationLabelsProvider(wh).future);
    expect(map.containsKey(p3), isFalse);
  });

  test('assignable locations: the tree parent-first, DEFAULT excluded', () async {
    final list = await container.read(assignableLocationsProvider(wh).future);
    // roots by code (B-02 < ZZ), a parent before its children.
    expect(list.map((e) => e.id), [bin2, zone, bin1]);
    expect(list[2].label, startsWith('— A-01'));
    expect(list.any((e) => e.label.contains('DEFAULT')), isFalse);
  });

  test('saver (local mode) replaces the set: primary last, removed unassigned, empty clears',
      () async {
    final save = container.read(productLocationsSaverProvider);
    await save(
      productId: p1,
      warehouseId: wh,
      locations: [
        (locationId: bin1, isPrimary: false),
        (locationId: bin2, isPrimary: true),
      ],
    );
    var rows = await db.productLocations(p1, warehouseId: wh);
    expect(rows.map((r) => r['bin_code']), ['B-02', 'A-01']);
    expect(rows.first['is_primary'], 1);

    await save(
      productId: p1,
      warehouseId: wh,
      locations: [(locationId: bin1, isPrimary: true)],
    );
    rows = await db.productLocations(p1, warehouseId: wh);
    expect(rows.single['bin_code'], 'A-01');
    expect(rows.single['is_primary'], 1);

    await save(productId: p1, warehouseId: wh, locations: const []);
    expect(await db.productLocations(p1, warehouseId: wh), isEmpty);
  });
}
