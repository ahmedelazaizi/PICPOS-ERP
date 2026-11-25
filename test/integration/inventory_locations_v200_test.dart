// v200 — inventory & warehouses P1 schema: location tree columns on
// `warehouse_locations`, the raw `product_locations` table, warehouse card
// columns, bond from/to locations, item-card columns and
// `commercial_papers.branch_id`.
//
// Covered: fresh database (onCreate), upgrade of a real v199-shaped file with
// data, idempotent re-run, existing data untouched and shown under the DEFAULT
// location («بدون موقع»), and — as there is no PostgreSQL in this harness —
// static PG-parity checks on the DDL source and on every sync registration
// list. (`product_locations` is the table the sync column-membership guard
// points at as its runtime proof.)
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/schema_version_limit.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/id_namespace_service.dart';

/// The columns v200 adds to existing tables.
const _v200Columns = <String, List<String>>{
  'warehouse_locations': ['name', 'notes', 'parent_id', 'location_type'],
  'warehouses': ['code', 'address', 'notes'],
  'inventory_bonds': ['from_location_id', 'to_location_id'],
  'inventory_bond_items': ['location_id'],
  'products': ['reorder_point', 'name_en', 'brand'],
  'commercial_papers': ['branch_id'],
};

Future<Set<String>> _columns(AppDatabase db, String table) async =>
    (await db.customSelect('PRAGMA table_info($table)').get())
        .map((r) => r.data['name'] as String)
        .toSet();

Future<bool> _tableExists(AppDatabase db, String table) async =>
    (await db.customSelect(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      variables: [Variable<String>(table)],
    ).get())
        .isNotEmpty;

Future<int> _count(AppDatabase db, String sql) async =>
    ((await db.customSelect(sql).getSingle()).data.values.first as num).toInt();

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    preMigrationBackupOverride = () async => 'test-no-backup';
  });
  tearDownAll(() => preMigrationBackupOverride = null);

  group('fresh database (onCreate)', () {
    late AppDatabase db;
    setUp(() async {
      db = AppDatabase.forTesting();
      await db.customSelect('SELECT 1').get();
    });
    tearDown(() => db.close());

    test('schema version is current (>= 200) and the backup guard knows it',
        () async {
      expect(db.schemaVersion, greaterThanOrEqualTo(200));
      expect(kMaxSupportedSchemaVersion, db.schemaVersion);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.first, db.schemaVersion);
    });

    test('every v200 column exists', () async {
      for (final entry in _v200Columns.entries) {
        final cols = await _columns(db, entry.key);
        expect(cols, containsAll(entry.value), reason: entry.key);
      }
    });

    test('product_locations has the sync columns and a unique triple', () async {
      expect(await _tableExists(db, 'product_locations'), isTrue);
      expect(await _columns(db, 'product_locations'), containsAll([
        'id', 'global_id', 'product_id', 'warehouse_id', 'location_id',
        'is_primary', 'created_at', 'last_modified_at', 'deleted_at',
        'origin_client_id', 'row_version',
      ]));
      final wh = (await db.getDefaultWarehouse())!.id;
      final p = await db.insertProduct(
          ProductsCompanion.insert(code: 'U-1', name: 'U'));
      final loc = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'U-A');
      await db.assignProductLocation(productId: p, warehouseId: wh, locationId: loc);
      await expectLater(
        db.customStatement(
          'INSERT INTO product_locations (global_id, product_id, warehouse_id, '
          'location_id) VALUES (?, ?, ?, ?)',
          ['dup-gid', p, wh, loc],
        ),
        throwsA(anything),
        reason: 'UNIQUE(product_id, warehouse_id, location_id)',
      );
    });

    test('the new Drift columns round-trip through the data classes', () async {
      final id = await db.insertProduct(ProductsCompanion.insert(
        code: 'ITEM-1', name: 'ThinkPad', nameEn: const Value('Lenovo ThinkPad'),
        brand: const Value('Lenovo'), reorderPoint: const Value(30),
      ));
      final product = (await db.getProductById(id))!;
      expect(product.nameEn, 'Lenovo ThinkPad');
      expect(product.brand, 'Lenovo');
      expect(product.reorderPoint, 30);
      final plain = (await db.getProductById(await db.insertProduct(
          ProductsCompanion.insert(code: 'ITEM-2', name: 'Plain'))))!;
      expect(plain.reorderPoint, isNull);
      expect(plain.nameEn, isNull);

      final wid = await db.insertWarehouse(WarehousesCompanion.insert(
        name: 'Card', code: const Value('WH-9'), address: const Value('إربد'),
        notes: const Value('ملاحظة'),
      ));
      final w = (await db.getWarehouseById(wid))!;
      expect([w.code, w.address, w.notes], ['WH-9', 'إربد', 'ملاحظة']);
    });

    test('a new DEFAULT bin barcode uses the warehouse global id', () async {
      final wid = await db.insertWarehouse(WarehousesCompanion.insert(
          name: 'Gid', globalId: const Value('wh-gid-777')));
      final bin = (await db.locationsForWarehouse(wid)).single;
      expect(bin['barcode'], 'BIN-wh-gid-777-DEFAULT');
      expect(bin['is_default'], 1);
    });

    test('the existing DEFAULT bin of the seeded warehouse is a plain root', () async {
      final wh = (await db.getDefaultWarehouse())!.id;
      final bin = (await db.locationsForWarehouse(wh)).single;
      expect(bin['parent_id'], isNull);
      expect(bin['name'], isNull);
    });
  });

  group('upgrade of a v199-shaped database file', () {
    late Directory dir;
    late File file;
    late int wh;
    late int productId;
    late int branchId;
    late Future<void> Function(AppDatabase) rebuildCommercialPapersWithoutBranch;

    /// Builds a database, fills it with data and strips everything v200 added,
    /// leaving `user_version = 199`.
    Future<void> buildV199File() async {
      dir = await Directory.systemTemp.createTemp('inv_v199_');
      file = File('${dir.path}/picpos_v199.db');
      final old = AppDatabase.withExecutor(NativeDatabase(file));
      await old.customSelect('SELECT 1').get();

      wh = (await old.getDefaultWarehouse())!.id;
      productId = await old.insertProduct(ProductsCompanion.insert(
          code: 'OLD-1', name: 'صنف قديم', costPrice: const Value(5),
          trackInventory: const Value(true)));
      await old.adjustStock(
          productId: productId, warehouseId: wh, quantity: 12, type: 'purchase',
          unitCost: 5);
      await old.insertBatch(ProductBatchesCompanion.insert(
        productId: productId, warehouseId: wh, batchNumber: 'OLD-LOT',
        expiryDate: DateTime.now().add(const Duration(days: 90)),
        quantity: const Value(12),
      ));
      await old.syncDefaultBinStock(productId, wh); // lot rows into DEFAULT
      expect(await old.warehouseBinDiscrepancies(), isEmpty,
          reason: 'anchor: reconciled before the strip');
      branchId = await old.into(old.branches)
          .insert(BranchesCompanion.insert(name: 'Old branch'));
      final safeId = await old.into(old.safes).insert(
          SafesCompanion.insert(name: 'Old safe', branchId: Value(branchId)));
      final partyId = await old.into(old.parties)
          .insert(PartiesCompanion.insert(name: 'Old party'));
      for (final (number, safe) in [('OLD-CHQ-1', safeId), ('OLD-CHQ-2', null)]) {
        await old.into(old.commercialPapers).insert(
          CommercialPapersCompanion.insert(
            paperNumber: number, type: 'cheque', direction: 'received',
            partyId: partyId, amount: 100, issueDate: DateTime.now(),
            dueDate: DateTime.now(), safeId: Value(safe),
          ),
        );
      }
      final bondId = await old.createInventoryBond(InventoryBondsCompanion.insert(
          bondNumber: 'OLD-BND', warehouseId: wh));
      await old.addInventoryBondItems([
        InventoryBondItemsCompanion.insert(
            bondId: bondId, productId: productId, quantity: 12),
      ]);

      // ── strip v200 (a build older than v200 has none of it) ──
      await old.customStatement('DROP TABLE product_locations');
      await old.customStatement('DROP INDEX IF EXISTS idx_warehouse_locations_parent');
      for (final entry in _v200Columns.entries) {
        if (entry.key == 'commercial_papers') continue; // FK column, rebuilt below
        for (final column in entry.value) {
          await old.customStatement(
              'ALTER TABLE ${entry.key} DROP COLUMN $column');
        }
      }
      await rebuildCommercialPapersWithoutBranch(old);
      await old.customStatement('PRAGMA user_version = 199');
      await old.close();
    }

    /// `branch_id` carries a FOREIGN KEY, which SQLite cannot DROP COLUMN:
    /// recreate the table from its own DDL minus that column.
    rebuildCommercialPapersWithoutBranch = (AppDatabase old) async {
      final create = (await old.customSelect(
        "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'commercial_papers'",
      ).getSingle()).data['sql'] as String;
      final stripped = create.replaceFirst(RegExp(r',\s*"?branch_id"?[^,]*'), '');
      expect(stripped, isNot(create), reason: 'the DDL really lost branch_id');
      final indexes = (await old.customSelect(
        "SELECT sql FROM sqlite_master WHERE type = 'index' AND "
        "tbl_name = 'commercial_papers' AND sql IS NOT NULL",
      ).get())
          .map((r) => r.data['sql'] as String)
          .toList();
      await old.customStatement('PRAGMA foreign_keys = OFF');
      await old.customStatement(
          stripped.replaceFirst('commercial_papers', 'commercial_papers__v199'));
      final cols = (await old.customSelect(
              'PRAGMA table_info(commercial_papers__v199)').get())
          .map((r) => r.data['name'])
          .join(', ');
      await old.customStatement(
          'INSERT INTO commercial_papers__v199 ($cols) '
          'SELECT $cols FROM commercial_papers');
      await old.customStatement('DROP TABLE commercial_papers');
      await old.customStatement(
          'ALTER TABLE commercial_papers__v199 RENAME TO commercial_papers');
      for (final sql in indexes) {
        await old.customStatement(sql);
      }
      await old.customStatement('PRAGMA foreign_keys = ON');
    };

    tearDown(() async {
      if (dir.existsSync()) await dir.delete(recursive: true);
    });

    test('anchor: the file really has the v199 shape', () async {
      await buildV199File();
      // Opening through AppDatabase would run the upgrade, so read the shape
      // with a bare executor stamped 199 (no migration, no beforeOpen work).
      final plain = NativeDatabase(file);
      await plain.ensureOpen(_NoUser());
      final names = (await plain.runSelect(
              "SELECT name FROM sqlite_master WHERE type='table'", const []))
          .map((r) => r['name'])
          .toSet();
      final uv = (await plain.runSelect('PRAGMA user_version', const []))
          .first
          .values
          .first;
      final cpCols = (await plain.runSelect(
              'PRAGMA table_info(commercial_papers)', const []))
          .map((r) => r['name'])
          .toSet();
      await plain.close();
      expect(names, isNot(contains('product_locations')));
      expect(cpCols, isNot(contains('branch_id')));
      expect(uv, 199);
    });

    test('opening it upgrades to current with every v200 column and the new table',
        () async {
      await buildV199File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.first, db.schemaVersion);
      for (final entry in _v200Columns.entries) {
        expect(await _columns(db, entry.key), containsAll(entry.value),
            reason: entry.key);
      }
      expect(await _tableExists(db, 'product_locations'), isTrue);
      expect(await _count(db, 'SELECT COUNT(*) FROM product_locations'), 0,
          reason: 'upgrade assigns no product to any location');
    });

    test('existing data is untouched and stays under the DEFAULT location',
        () async {
      await buildV199File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);

      final product = (await db.getProductById(productId))!;
      expect(product.name, 'صنف قديم');
      expect(product.costPrice, 5);
      expect(product.currentStock, 12);
      expect(product.reorderPoint, isNull);
      expect(product.nameEn, isNull);
      expect(product.brand, isNull);
      final balance = await (db.select(db.inventoryBalances)
            ..where((b) => b.productId.equals(productId)))
          .getSingle();
      expect(balance.quantity, 12);
      expect(await db.getProductBatches(productId), hasLength(1));
      expect(await _count(db, 'SELECT COUNT(*) FROM commercial_papers'), 2);
      final bond = (await db.select(db.inventoryBonds).get()).single;
      expect(bond.fromLocationId, isNull);
      expect(bond.toLocationId, isNull);
      expect((await db.getInventoryBondItems(bond.id)).single.locationId, isNull);

      // One location only — DEFAULT, a plain root — and it holds the stock.
      final locations = await db.locationsForWarehouse(wh);
      expect(locations, hasLength(1));
      final defaultBin = locations.single;
      expect(defaultBin['is_default'], 1);
      expect(defaultBin['parent_id'], isNull);
      expect(defaultBin['location_type'], isNull);
      expect(
        await db.locationStockQuantity(productId, wh, defaultBin['id'] as int),
        12,
      );
      expect(await db.primaryLocations(wh), isEmpty,
          reason: 'no assigned location => the UI shows «بدون موقع»');
      expect(await db.warehouseBinDiscrepancies(), isEmpty);
      expect((await db.locationTree(wh)).single.isDefault, isTrue);
    });

    test('commercial papers are backfilled from the safe\'s branch', () async {
      await buildV199File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      final papers = await db.select(db.commercialPapers).get();
      expect(papers.singleWhere((p) => p.paperNumber == 'OLD-CHQ-1').branchId,
          branchId);
      expect(papers.singleWhere((p) => p.paperNumber == 'OLD-CHQ-2').branchId,
          isNull);
    });

    test('the upgraded database works with the new features', () async {
      await buildV199File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      final zone = await db.saveWarehouseLocation(
          warehouseId: wh, binCode: 'Z-1', locationType: 'zone');
      final bin = await db.saveWarehouseLocation(
          warehouseId: wh, binCode: 'Z-1-B1', parentId: zone, locationType: 'bin');
      await db.assignProductLocation(
          productId: productId, warehouseId: wh, locationId: bin);
      expect((await db.primaryLocations(wh))[productId]!['bin_code'], 'Z-1-B1');
      final root = (await db.locationTree(wh)).singleWhere((n) => n.code == 'Z-1');
      expect(root.children.single.code, 'Z-1-B1');
    });

    test('re-running the migration is idempotent and keeps data', () async {
      await buildV199File();
      final db = AppDatabase.withExecutor(NativeDatabase(file));
      addTearDown(db.close);
      final loc = await db.saveWarehouseLocation(warehouseId: wh, binCode: 'KEEP-1');
      await db.assignProductLocation(
          productId: productId, warehouseId: wh, locationId: loc);
      final before = {
        for (final t in _v200Columns.keys) t: await _columns(db, t),
      };

      await db.runOnUpgrade(Migrator(db), 199, 200);
      await db.runOnUpgrade(Migrator(db), 199, 200);
      await db.ensureInventoryLocationsV200();
      await db.ensureWarehouseLocationsSchema();

      for (final t in _v200Columns.keys) {
        expect(await _columns(db, t), before[t], reason: t);
      }
      expect(await _count(db, 'SELECT COUNT(*) FROM product_locations'), 1);
      expect((await db.productLocations(productId)).single['bin_code'], 'KEEP-1');
      expect(await _count(db, 'SELECT COUNT(*) FROM products'), greaterThan(0));
      expect(await db.warehouseBinDiscrepancies(), isEmpty);
    });
  });

  group('PostgreSQL parity (static — no PG server in this harness)', () {
    late String schemaSrc;
    setUpAll(() {
      schemaSrc =
          File('lib/data/database/warehouse_locations_schema.dart').readAsStringSync();
    });

    test('the PG DDL is the SERIAL/BIGINT twin of the SQLite DDL', () {
      final pg = schemaSrc.substring(
          schemaSrc.indexOf('const _productLocationsPgSql'),
          schemaSrc.indexOf('const _warehousePgSql'));
      final lite = schemaSrc.substring(
          schemaSrc.indexOf('const _productLocationsSqliteSql'),
          schemaSrc.indexOf('const _productLocationsPgSql'));
      expect(pg, contains('id SERIAL PRIMARY KEY'));
      expect(pg, contains('created_at BIGINT NOT NULL DEFAULT EXTRACT(EPOCH FROM NOW())::bigint'));
      expect(pg, isNot(contains('AUTOINCREMENT')));
      expect(pg, isNot(contains('strftime')));
      expect(lite, contains('INTEGER PRIMARY KEY AUTOINCREMENT'));
      for (final fragment in [
        'CREATE TABLE IF NOT EXISTS product_locations',
        'global_id TEXT UNIQUE',
        'REFERENCES products(id)',
        'REFERENCES warehouses(id)',
        'REFERENCES warehouse_locations(id)',
        'UNIQUE(product_id, warehouse_id, location_id)',
        'CREATE INDEX IF NOT EXISTS idx_product_locations_location',
        'last_modified_at', 'deleted_at', 'origin_client_id', 'row_version',
      ]) {
        expect(pg, contains(fragment), reason: 'PG: $fragment');
        expect(lite, contains(fragment), reason: 'SQLite: $fragment');
      }
    });

    test('added columns go through ADD COLUMN IF NOT EXISTS on PG with a PG '
        'float type for reorder_point', () {
      expect(schemaSrc, contains("'reorder_point \${_isPostgres ? 'DOUBLE PRECISION' : 'REAL'}'"));
      final helper = File('lib/data/database/distribution_model_schema.dart')
          .readAsStringSync();
      expect(helper, contains('ADD COLUMN IF NOT EXISTS'));
      expect(schemaSrc, contains('ensureInventoryLocationsV200();'),
          reason: 'the boot path (the only PG path) runs the v200 DDL');
    });

    test('product_locations is on every sync / parity registration list', () {
      expect(DeltaPullService.pullTables, contains('product_locations'));
      expect(IdNamespaceService.namespacedTables, contains('product_locations'));
      expect(AppDatabase.syncHardenedTablesForTest, contains('product_locations'));
      final pullOrder = DeltaPullService.pullTables;
      expect(pullOrder.indexOf('product_locations'),
          greaterThan(pullOrder.indexOf('warehouse_locations')));
      expect(pullOrder.indexOf('product_locations'),
          greaterThan(pullOrder.indexOf('products')));
      final apiTables =
          File('lib/services/api/routes/api_sync_pull_tables.dart').readAsStringSync();
      expect("'product_locations'".allMatches(apiTables), hasLength(2),
          reason: 'branch-scoped list and transactional list');
      final parity =
          File('lib/data/database/database_pg_parity.dart').readAsStringSync();
      expect(parity, contains("'product_locations'"));
      final delta =
          File('lib/services/delta_pull_service.dart').readAsStringSync();
      expect("'product_locations'".allMatches(delta), hasLength(3),
          reason: 'pullTables + the two full-sync exclusion lists');
    });
  });
}

class _NoUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 199;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}
