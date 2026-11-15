import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/delta_pull_reconcile.dart';
import 'package:picpos_erp/services/delta_pull_service.dart';
import 'package:picpos_erp/services/delta_upsert_sql.dart';

/// Inserts a row filling every NOT NULL column that has no default.
Future<void> insertMin(AppDatabase db, String table, Map<String, Object?> v) async {
  final cols = await db.customSelect('PRAGMA table_info($table)').get();
  final row = <String, Object?>{...v};
  for (final c in cols) {
    final name = c.read<String>('name');
    if (row.containsKey(name)) continue;
    final notNull = c.read<int>('notnull') == 1;
    final hasDefault = c.data['dflt_value'] != null;
    final pk = c.read<int>('pk') == 1;
    if (!notNull || hasDefault || pk) continue;
    final type = c.read<String>('type').toUpperCase();
    row[name] = type.contains('INT') ? 0 : (type.contains('REAL') ? 0.0 : 'x-$name');
  }
  final names = row.keys.join(', ');
  final ph = List.filled(row.length, '?').join(', ');
  await db.customStatement('INSERT INTO $table ($names) VALUES ($ph)', row.values.toList());
}

Future<Map<String, Object?>> one(AppDatabase db, String sql) async =>
    (await db.customSelect(sql).getSingle()).data;

Future<List<Map<String, Object?>>> all(AppDatabase db, String sql,
        [List<Variable> v = const []]) async =>
    [for (final r in await db.customSelect(sql, variables: v).get()) r.data];

void main() {
  late AppDatabase server;
  late AppDatabase client;

  setUp(() {
    server = AppDatabase.forTesting();
    client = AppDatabase.forTesting();
    DeltaPullService.instance.initialize(client);
  });
  tearDown(() async {
    await server.close();
    await client.close();
  });

  group('(i) warehouse_locations: both machines created the DEFAULT bin', () {
    Future<void> seed({required String barcode}) async {
      for (final db in [server, client]) {
        await db.customStatement('DELETE FROM warehouse_locations');
        await db.customStatement('DELETE FROM warehouses WHERE id = 77');
        await insertMin(db, 'warehouses',
            {'id': 77, 'name': 'Main-77', 'global_id': 'wh-gid-77'});
      }
      await insertMin(server, 'warehouse_locations', {
        'id': 5, 'global_id': 'loc-server', 'warehouse_id': 77,
        'bin_code': 'DEFAULT', 'barcode': barcode, 'is_default': 1,
        'last_modified_at': 1000,
      });
      // the client made its OWN default bin, id from the client id floor
      await insertMin(client, 'warehouse_locations', {
        'id': 1000000001, 'global_id': 'loc-client', 'warehouse_id': 77,
        'bin_code': 'DEFAULT', 'barcode': barcode, 'is_default': 1,
      });
    }

    for (final legacy in [true, false]) {
      test(
          'server DEFAULT bin is adopted by the client DEFAULT bin '
          '(${legacy ? "legacy BIN-<id>" : "BIN-<warehouse gid>"} barcode)',
          () async {
        final barcode = legacy ? 'BIN-77-DEFAULT' : 'BIN-wh-gid-77-DEFAULT';
        await seed(barcode: barcode);
        final serverRow = await one(server, 'SELECT * FROM warehouse_locations');

        // Reproduction: the plain upsert (what failed in the field) clashes.
        expect(
          () => client.customStatement(
              deltaUpsertSql('warehouse_locations', Map.of(serverRow)),
              serverRow.values.toList()),
          throwsA(anything),
          reason: 'UNIQUE(barcode / warehouse_id,bin_code) clash on pull',
        );

        await DeltaPullService.instance
            .upsertRowForTest('warehouse_locations', Map.of(serverRow));

        final rows = await all(client,
            'SELECT * FROM warehouse_locations WHERE warehouse_id = 77');
        expect(rows, hasLength(1), reason: 'never a second DEFAULT per warehouse');
        expect(rows.single['is_default'], 1);
        expect(rows.single['global_id'], 'loc-server', reason: 'adopts the server identity');
        expect(rows.single['barcode'], barcode);
        expect(rows.single['id'], 1000000001, reason: 'local id (and FKs to it) kept');
        final map = await all(client,
            "SELECT local_id FROM remote_id_mappings WHERE table_name = 'warehouse_locations' AND remote_id = 5");
        expect(map.single['local_id'], 1000000001);

        // the second pull of the same row is idempotent
        await DeltaPullService.instance
            .upsertRowForTest('warehouse_locations', Map.of(serverRow));
        expect(
            await all(client, 'SELECT id FROM warehouse_locations WHERE warehouse_id = 77'),
            hasLength(1));
      });
    }

    test('children of the bin follow it: location_stock.location_id is remapped',
        () async {
      await seed(barcode: 'BIN-77-DEFAULT');
      final serverRow = await one(server, 'SELECT * FROM warehouse_locations');
      await DeltaPullService.instance
          .upsertRowForTest('warehouse_locations', Map.of(serverRow));
      final remapped = await DeltaPullReconcile.remapParents(
          client, 'location_stock', {'id': 9, 'location_id': 5, 'quantity': 3});
      expect(remapped['location_id'], 1000000001);
      expect(remapped['quantity'], 3);
    });

    test('a non-default bin and a row without a mapping are left alone', () async {
      final same = {'id': 1, 'location_id': 4242};
      expect(await DeltaPullReconcile.remapParents(client, 'location_stock', same),
          same);
      expect(await DeltaPullReconcile.localDefaultBinId(
              client, {'is_default': 0, 'warehouse_id': 77}),
          isNull);
    });
  });

  group('(ii) sales_invoice_items: offline sale accepted under another id', () {
    const invGid = 'inv-gid-1';
    const itemGid = 'item-gid-1';

    late int uid;
    Future<void> seedBoth() async {
      uid = (await one(client, 'SELECT id FROM users ORDER BY id LIMIT 1'))['id'] as int;
      expect((await one(server, 'SELECT id FROM users ORDER BY id LIMIT 1'))['id'], uid);
      for (final db in [server, client]) {
        await insertMin(db, 'warehouses', {'id': 77, 'name': 'W', 'global_id': 'wh-gid-77'});
        await insertMin(db, 'products', {'id': 500, 'name': 'P', 'global_id': 'prod-500'});
      }
      // client: sale created offline with ID-FLOOR ids
      await insertMin(client, 'sales_invoices', {
        'id': 1000000001, 'global_id': invGid, 'invoice_number': 'POS-9',
        'warehouse_id': 77, 'user_id': uid,
      });
      await insertMin(client, 'sales_invoice_items', {
        'id': 1000000001, 'global_id': itemGid, 'invoice_id': 1000000001,
        'product_id': 500,
      });
      // server: accepted the same sale under id 9 / 31
      await insertMin(server, 'sales_invoices', {
        'id': 9, 'global_id': invGid, 'invoice_number': 'POS-9', 'last_modified_at': 2000,
        'warehouse_id': 77, 'user_id': uid,
      });
      await insertMin(server, 'sales_invoice_items', {
        'id': 31, 'global_id': itemGid, 'invoice_id': 9, 'product_id': 500,
        'last_modified_at': 2000,
      });
    }

    test('pulling the same invoice + items (same global_id) reconciles onto the '
        'local rows: one invoice, one item, FK intact', () async {
      await seedBoth();
      final inv = await one(server, 'SELECT * FROM sales_invoices');
      final item = await one(server, 'SELECT * FROM sales_invoice_items');

      await DeltaPullService.instance.upsertRowForTest('sales_invoices', Map.of(inv));
      await DeltaPullService.instance.upsertRowForTest('sales_invoice_items', Map.of(item));

      final invs = await all(client, 'SELECT id, global_id FROM sales_invoices');
      final items = await all(client, 'SELECT id, invoice_id, global_id FROM sales_invoice_items');
      expect(invs, hasLength(1));
      expect(items, hasLength(1), reason: 'no duplicate line');
      expect(items.single['id'], 1000000001);
      expect(items.single['invoice_id'], 1000000001,
          reason: 'parent id remapped from server 9 to the local invoice');
      final fk = await all(client, 'PRAGMA foreign_key_check(sales_invoice_items)');
      expect(fk, isEmpty, reason: 'no dangling parent');
    });

    test(
        'DEFECT-057: server item with a DIFFERENT global_id merges into the '
        'local twin (no doubled line); two identical lines pair one-to-one',
        () async {
      await seedBoth();
      // second identical local line + its server twin, both with fresh gids
      await insertMin(client, 'sales_invoice_items', {
        'id': 1000000002, 'global_id': 'local-item-2', 'invoice_id': 1000000001,
        'product_id': 500, 'quantity': 2.0, 'unit_price': 100.0, 'total': 200.0,
      });
      await client.customStatement(
          'UPDATE sales_invoice_items SET quantity = 2.0, unit_price = 100.0, '
          "total = 200.0 WHERE id = 1000000001");
      await insertMin(server, 'sales_invoice_items', {
        'id': 32, 'global_id': 'srv-item-2', 'invoice_id': 9, 'product_id': 500,
        'quantity': 2.0, 'unit_price': 100.0, 'total': 200.0,
        'last_modified_at': 2000,
      });
      await server.customStatement(
          "UPDATE sales_invoice_items SET global_id = 'srv-item-1', quantity = 2.0, "
          "unit_price = 100.0, total = 200.0 WHERE id = 31");
      final inv = await one(server, 'SELECT * FROM sales_invoices');
      await DeltaPullService.instance.upsertRowForTest('sales_invoices', Map.of(inv));
      for (final r in await all(server, 'SELECT * FROM sales_invoice_items ORDER BY id')) {
        await DeltaPullService.instance.upsertRowForTest('sales_invoice_items', Map.of(r));
      }
      final items = await all(client,
          'SELECT id, global_id FROM sales_invoice_items ORDER BY id');
      expect(items, hasLength(2), reason: 'one line per server line, not doubled');
      expect(items.map((r) => r['global_id']).toSet(), {'srv-item-1', 'srv-item-2'});
      expect(items.map((r) => r['id']).toSet(), {1000000001, 1000000002});
    });

    test('without the remap the same pull would dangle (reproduction)', () async {
      await seedBoth();
      final item = await one(server, 'SELECT * FROM sales_invoice_items');
      // raw in-place update = what the old code did => FK violation, counted
      // as a failing row on every pull (the field log).
      await expectLater(
          client.customStatement(
              'UPDATE sales_invoice_items SET invoice_id = ? WHERE id = ?',
              [item['invoice_id'], 1000000001]),
          throwsA(anything));
    });
  });
}
