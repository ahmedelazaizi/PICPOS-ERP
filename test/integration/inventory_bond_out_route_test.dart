// Inventory plan P2b — `POST /api/inventory/bond` with `type: 'out'` (issue
// voucher «سند إخراج»). The handler used to treat EVERY bond as an addition, so
// an out bond from a client desktop ADDED stock. It now goes through
// InventoryService.createIssueBond: negative movement at the item's weighted
// average cost (CostBasisResolver; the warehouse average only guards cost 0 —
// DEFECT-028), never below zero, balanced journal entry, atomic, deduped on
// its globalId, locations validated against the warehouse.
import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int rice;

  setUp(() async {
    h = await WhHarness.create();
    rice = await h.product('RICE');
    // 10 units at cost 10 in A1: average cost 10
    await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
    await h.pairKind('pos-1', 'pos');
    await h.db.customStatement("UPDATE warehouses SET global_id = 'wh-gid-a1' WHERE id = ${h.a1}");
  });
  tearDown(() => h.dispose());

  Future<WhReply> bond(int user, Map<String, Object?> body, {String device = 'pos-1'}) async {
    final res = await h.app(Request('POST', Uri.parse('http://lan/api/inventory/bond'),
        headers: {
          'authorization': 'Bearer ${h.tokens[device]}',
          'x-device-id': device,
          'x-session-token': ApiSessionToken.mint(user),
          'content-type': 'application/json',
        },
        body: jsonEncode(body)));
    return WhReply(res.statusCode, await res.readAsString());
  }

  Map<String, Object?> out(num qty, {String? gid, int? wh, Object? location, Map<String, Object?> extra = const {}}) => {
        'type': 'out',
        'warehouseId': wh ?? h.a1,
        'globalId': ?gid,
        'notes': 'تالف',
        'locationId': ?location,
        'items': [
          {'productId': rice, 'quantity': qty, 'unitCost': 999},
        ],
        ...extra,
      };

  Future<List<InventoryBond>> outBonds() => (h.db.select(h.db.inventoryBonds)
        ..where((b) => b.type.equals('out')))
      .get();

  Future<int> journalCount() async =>
      (await h.db.customSelect('SELECT COUNT(*) AS c FROM journal_entries').getSingle()).data['c'] as int;

  group('type == out', () {
    test('stock goes OUT (it used to go in), at the server average cost, with a balanced journal entry', () async {
      final before = await journalCount();
      final r = await bond(h.manager, out(4, gid: 'out-gid-0001'));
      expect(r.status, 200, reason: r.text);
      final bondId = r.json['serverId'] as int;
      expect(await h.stock(rice, h.a1), 6);

      final b = (await outBonds()).single;
      expect([b.id, b.warehouseId, b.globalId, b.createdBy], [bondId, h.a1, 'out-gid-0001', h.manager]);
      final item = await (h.db.select(h.db.inventoryBondItems)..where((i) => i.bondId.equals(bondId))).getSingle();
      expect(item.quantity, -4);
      expect(item.unitCost, 10, reason: 'the cost is the warehouse average, not the 999 the caller sent');

      final move = await (h.db.select(h.db.stockMovements)
            ..where((m) => m.productId.equals(rice) & m.movementType.equals('bond_out')))
          .getSingle();
      expect([move.quantity, move.warehouseId], [-4, h.a1]);

      expect(await journalCount(), before + 1);
      final entry = await (h.db.select(h.db.journalEntries)
            ..where((e) => e.referenceType.equals('inventory_bond') & e.referenceId.equals(bondId)))
          .getSingle();
      final lines = await (h.db.select(h.db.journalEntryLines)..where((l) => l.entryId.equals(entry.id))).get();
      final inventory = await h.db.getAccountByPurpose('inventory');
      final shrinkage = await h.db.getAccountByPurpose('inventory_shrinkage');
      final debit = lines.singleWhere((l) => l.debit > 0);
      final credit = lines.singleWhere((l) => l.credit > 0);
      expect([debit.accountId, debit.debit], [shrinkage!.id, 40]);
      expect([credit.accountId, credit.credit], [inventory!.id, 40]);
    });

    test('DEFECT-028: zero_cost_policy=block and no known cost → 422 cost_required, nothing written', () async {
      final free = await h.product('FREE', cost: 0);
      await h.db.adjustStock(productId: free, warehouseId: h.a1, quantity: 5, type: 'adjustment');
      await h.db.setSetting('zero_cost_policy', 'block');
      final before = await journalCount();
      final r = await bond(h.manager, {
        ...out(1, gid: 'out-gid-free'),
        'items': [
          {'productId': free, 'quantity': 1},
        ],
      });
      expect([r.status, r.error], [422, 'cost_required']);
      expect(await h.stock(free, h.a1), 5);
      expect(await outBonds(), isEmpty);
      expect(await journalCount(), before);
    });

    test('a negative quantity also issues (the sign is irrelevant for an out bond)', () async {
      final r = await bond(h.manager, out(-3));
      expect(r.status, 200, reason: r.text);
      expect(await h.stock(rice, h.a1), 7);
    });

    test('the guard refuses an over-issue (409 insufficient_stock) and leaves no trace', () async {
      await h.db.setSetting('enable_negative_sales', 'true'); // sales setting: irrelevant here
      final before = await journalCount();
      final r = await bond(h.manager, out(11, gid: 'out-gid-0002'));
      expect([r.status, r.error], [409, 'insufficient_stock']);
      expect(await h.stock(rice, h.a1), 10);
      expect(await outBonds(), isEmpty, reason: 'the bond rolled back with the failed line');
      expect(await journalCount(), before);
    });

    test('one short line rolls the WHOLE bond back', () async {
      final other = await h.product('SUGAR');
      await h.db.adjustStock(productId: other, warehouseId: h.a1, quantity: 1, type: 'purchase', unitCost: 5);
      final r = await bond(h.manager, {
        ...out(2),
        'items': [
          {'productId': rice, 'quantity': 2},
          {'productId': other, 'quantity': 5},
        ],
      });
      expect(r.status, 409, reason: r.text);
      expect(await h.stock(rice, h.a1), 10, reason: 'the first line did not stay applied');
      expect(await h.stock(other, h.a1), 1);
    });

    test('a replay with the same globalId issues once and answers dedup', () async {
      final first = await bond(h.manager, out(4, gid: 'out-gid-0003'));
      final replay = await bond(h.manager, out(4, gid: 'out-gid-0003'));
      expect(replay.status, 200, reason: replay.text);
      expect(replay.json['dedup'], true);
      expect(replay.json['serverId'], first.json['serverId']);
      expect(await h.stock(rice, h.a1), 6);
      expect(await outBonds(), hasLength(1));
    });

    test('two requests with the same globalId at once issue once', () async {
      final r = await Future.wait([
        bond(h.manager, out(4, gid: 'out-gid-0004')),
        bond(h.manager, out(4, gid: 'out-gid-0004')),
      ]);
      expect(r.map((x) => x.status), [200, 200], reason: r.map((x) => x.text).join(' | '));
      expect(await h.stock(rice, h.a1), 6);
    });

    test('warehouse and product may be named by globalId', () async {
      final wh = await h.db.getWarehouseById(h.a1);
      final product = await h.db.getProductById(rice);
      final r = await bond(h.manager, {
        'type': 'out',
        'warehouseId': 987654, // a stale local id
        'warehouseGlobalId': wh!.globalId,
        'items': [
          {'productId': 424242, 'productGlobalId': product!.globalId, 'quantity': 2},
        ],
      });
      expect(r.status, 200, reason: r.text);
      expect(await h.stock(rice, h.a1), 8);
    });

    test('zero quantity and an empty bond are 400', () async {
      expect((await bond(h.manager, out(0))).status, 400);
      expect((await bond(h.manager, {...out(1), 'items': []})).status, 400);
      expect(await h.stock(rice, h.a1), 10);
    });
  });

  group('locations on an out bond', () {
    late int bin, foreignBin;
    setUp(() async {
      bin = await h.db.saveWarehouseLocation(warehouseId: h.a1, binCode: 'A1-BIN');
      foreignBin = await h.db.saveWarehouseLocation(warehouseId: h.a2, binCode: 'A2-BIN');
    });

    Future<String> gidOf(int id) async => (await h.db
            .customSelect('SELECT global_id FROM warehouse_locations WHERE id = $id')
            .getSingle())
        .data['global_id'] as String;

    test('the location is stored on the bond and its line and stamped on the movement', () async {
      final r = await bond(h.manager, {...out(2, gid: 'out-loc-0001'), 'locationGlobalId': await gidOf(bin)});
      expect(r.status, 200, reason: r.text);
      final b = (await outBonds()).single;
      expect(b.fromLocationId, bin);
      final item = await (h.db.select(h.db.inventoryBondItems)..where((i) => i.bondId.equals(b.id))).getSingle();
      expect(item.locationId, bin);
      final move = await h.db
          .customSelect('SELECT location_id FROM stock_movements WHERE movement_type = ?',
              variables: [Variable<String>('bond_out')])
          .getSingle();
      expect(move.data['location_id'], bin);
    });

    test('location_warehouse_mismatch: a location of another warehouse is refused, stock untouched', () async {
      final header = await bond(h.manager, out(2, location: foreignBin));
      expect([header.status, header.error], [422, 'location_warehouse_mismatch']);
      final line = await bond(h.manager, {
        ...out(2),
        'items': [{'productId': rice, 'quantity': 2, 'locationId': foreignBin}],
      });
      expect([line.status, line.error], [422, 'location_warehouse_mismatch']);
      expect(await h.stock(rice, h.a1), 10);
      expect(await outBonds(), isEmpty);
    });

    test('an unknown location global id is 422 location_not_found', () async {
      final r = await bond(h.manager, {...out(1), 'locationGlobalId': 'nope-nope-nope'});
      expect([r.status, r.error], [422, 'location_not_found']);
    });

    test('with bins on, the bin is checked and drained too', () async {
      await h.db.setSetting('warehouse_bins_enabled', 'true');
      await h.db.customStatement(
          'INSERT INTO location_stock (product_id, warehouse_id, location_id, quantity) '
          'VALUES ($rice, ${h.a1}, $bin, 3)');
      final tooMuch = await bond(h.manager, out(5, location: bin));
      expect([tooMuch.status, tooMuch.error], [409, 'insufficient_stock'],
          reason: 'the warehouse has 10 but the bin only 3');
      expect(await h.stock(rice, h.a1), 10);
      final ok = await bond(h.manager, out(2, location: bin));
      expect(ok.status, 200, reason: ok.text);
      expect(await h.db.locationStockQuantity(rice, h.a1, bin), 1);
      expect(await h.stock(rice, h.a1), 8);
    });
  });

  group('type == in keeps adding, now with locations', () {
    test('an in bond still adds stock', () async {
      final r = await bond(h.manager, {
        'type': 'in', 'warehouseId': h.a1, 'globalId': 'in-gid-0001',
        'items': [{'productId': rice, 'quantity': 5, 'unitCost': 10}],
      });
      expect(r.status, 200, reason: r.text);
      expect(await h.stock(rice, h.a1), 15);
    });

    test('header and line locations are validated, stored and stamped', () async {
      final bin = await h.db.saveWarehouseLocation(warehouseId: h.a1, binCode: 'IN-BIN');
      final foreign = await h.db.saveWarehouseLocation(warehouseId: h.a2, binCode: 'IN-FOREIGN');
      final bad = await bond(h.manager, {
        'type': 'in', 'warehouseId': h.a1, 'locationId': foreign,
        'items': [{'productId': rice, 'quantity': 5, 'unitCost': 10}],
      });
      expect([bad.status, bad.error], [422, 'location_warehouse_mismatch']);
      expect(await h.stock(rice, h.a1), 10);
      final ok = await bond(h.manager, {
        'type': 'in', 'warehouseId': h.a1, 'locationId': bin,
        'items': [{'productId': rice, 'quantity': 5, 'unitCost': 10}],
      });
      expect(ok.status, 200, reason: ok.text);
      final saved = await (h.db.select(h.db.inventoryBonds)
            ..where((b) => b.id.equals(ok.json['serverId'] as int)))
          .getSingle();
      expect(saved.toLocationId, bin);
      final stamped = await h.db
          .customSelect('SELECT location_id FROM stock_movements WHERE movement_type = ?',
              variables: [Variable<String>('bond_in')])
          .getSingle();
      expect(stamped.data['location_id'], bin);
    });
  });

  group('permissions and scope', () {
    test('without inventory_edit the call is 403 and nothing moves', () async {
      final r = await bond(h.clerk, out(1));
      expect(r.status, 403, reason: r.text);
      expect(await h.stock(rice, h.a1), 10);
    });

    test('a user whose warehouse scope excludes the warehouse is 403 warehouse_scope', () async {
      await h.db.customStatement('DELETE FROM user_warehouse_access WHERE user_id = ${h.manager}');
      await h.db.into(h.db.userWarehouseAccess)
          .insert(UserWarehouseAccessCompanion.insert(userId: h.manager, warehouseId: h.a2));
      final r = await bond(h.manager, out(1));
      expect([r.status, r.error], [403, 'warehouse_scope']);
      expect(await h.stock(rice, h.a1), 10);
    });

    test('a warehouse phone never reaches the route', () async {
      final r = await bond(h.manager, out(1), device: 'wh-A');
      expect([r.status, r.error], [403, 'device_scope']);
    });
  });
}
