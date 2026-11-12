// WH-028: `POST /api/inventory/transfer` (LAN desktops / mirrors / replays) used
// to call adjustStock twice: a negative quantity reversed the direction and an
// empty source went negative. It now runs the desktop pipeline (`transferStock`).
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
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
    await h.db.adjustStock(productId: rice, warehouseId: h.a1, quantity: 10, type: 'purchase', unitCost: 10);
    await h.pairKind('pos-1', 'pos');
  });
  tearDown(() => h.dispose());

  Future<WhReply> transfer(int user, Map<String, Object?> body, {String device = 'pos-1'}) async {
    final res = await h.app(Request('POST', Uri.parse('http://lan/api/inventory/transfer'),
        headers: {
          'authorization': 'Bearer ${h.tokens[device]}',
          'x-device-id': device,
          'x-session-token': ApiSessionToken.mint(user),
          'content-type': 'application/json',
        },
        body: jsonEncode(body)));
    return WhReply(res.statusCode, await res.readAsString());
  }

  Map<String, Object?> body(num qty, {String? gid}) => {
        'fromWarehouseId': h.a1,
        'toWarehouseId': h.a2,
        'globalId': ?gid,
        'items': [
          {'productId': rice, 'quantity': qty},
        ],
      };

  test('a negative quantity no longer reverses the transfer', () async {
    final r = await transfer(h.admin, body(-3));
    expect(r.status, 400, reason: r.text);
    expect(await h.stock(rice, h.a1), 10);
    expect(await h.stock(rice, h.a2), 0);
  });

  test('stock never goes negative, even with enable_negative_sales', () async {
    await h.db.setSetting('enable_negative_sales', 'true');
    final r = await transfer(h.admin, body(11));
    expect(r.status, 409, reason: r.text);
    expect(await h.stock(rice, h.a1), 10);
    expect(await h.stock(rice, h.a2), 0);
  });

  test('a valid transfer moves the stock once and a replay with the same globalId does not repeat it', () async {
    final ok = await transfer(h.admin, body(4, gid: 'trf-gid-0001'));
    expect(ok.status, 200, reason: ok.text);
    expect(await h.stock(rice, h.a1), 6);
    expect(await h.stock(rice, h.a2), 4);
    final replay = await transfer(h.admin, body(4, gid: 'trf-gid-0001'));
    expect(replay.status, 200);
    expect(await h.stock(rice, h.a1), 6);
    final lines = await h.db.select(h.db.journalEntryLines).get();
    expect(lines.fold<double>(0, (s, l) => s + l.debit), closeTo(lines.fold<double>(0, (s, l) => s + l.credit), 0.01));
  });

  test('the same warehouse on both sides is refused', () async {
    final r = await transfer(h.admin, {...body(1), 'toWarehouseId': h.a1});
    expect(r.status, 400);
  });

  test('WH-028: a user whose warehouse scope excludes the SOURCE is refused 403 warehouse_scope, stock untouched', () async {
    // the stock manager may transfer but is limited to warehouse A2 only
    await h.db.customStatement('DELETE FROM user_warehouse_access WHERE user_id = ${h.manager}');
    await h.db.into(h.db.userWarehouseAccess).insert(UserWarehouseAccessCompanion.insert(userId: h.manager, warehouseId: h.a2));
    final r = await transfer(h.manager, body(4));
    expect(r.status, 403, reason: r.text);
    expect(r.error, 'warehouse_scope');
    expect(await h.stock(rice, h.a1), 10);
    expect(await h.stock(rice, h.a2), 0);
  });

  test('WH-028: the bond and the journal carry the SESSION user, not the userId of the body', () async {
    final ok = await transfer(h.admin, {...body(4, gid: 'trf-gid-0002'), 'userId': h.clerk});
    expect(ok.status, 200, reason: ok.text);
    final bond = await (h.db.select(h.db.inventoryBonds)..where((b) => b.globalId.equals('trf-gid-0002'))).getSingle();
    expect(bond.createdBy, h.admin);
  });

  test('WH-028: two requests with the same globalId at once move the stock once', () async {
    final r = await Future.wait([transfer(h.admin, body(4, gid: 'trf-gid-0003')), transfer(h.admin, body(4, gid: 'trf-gid-0003'))]);
    expect(r.map((x) => x.status), [200, 200], reason: r.map((x) => x.text).join(' | '));
    expect(await h.stock(rice, h.a1), 6);
    expect(await h.stock(rice, h.a2), 4);
  });

  group('v200 storage locations on the transfer', () {
    late int fromBin, toBin, foreignBin;

    Future<Map<String, Object?>> bondRow(String gid) async => (await h.db
            .customSelect('SELECT from_location_id, to_location_id FROM inventory_bonds WHERE global_id = ?',
                variables: [Variable<String>(gid)])
            .getSingle())
        .data
        .cast<String, Object?>();

    Future<String> gidOf(int locationId) async => (await h.db
            .customSelect('SELECT global_id FROM warehouse_locations WHERE id = $locationId')
            .getSingle())
        .data['global_id'] as String;

    setUp(() async {
      fromBin = await h.db.saveWarehouseLocation(warehouseId: h.a1, binCode: 'A1-BIN');
      toBin = await h.db.saveWarehouseLocation(warehouseId: h.a2, binCode: 'A2-BIN');
      foreignBin = await h.db.saveWarehouseLocation(warehouseId: h.b1, binCode: 'B1-BIN');
    });

    test('both locations are stored on the bond and stamped on both stock movements', () async {
      final r = await transfer(h.admin, {
        ...body(4, gid: 'trf-loc-0001'),
        'fromLocationId': fromBin,
        'toLocationId': toBin,
      });
      expect(r.status, 200, reason: r.text);
      expect(await bondRow('trf-loc-0001'), {'from_location_id': fromBin, 'to_location_id': toBin});
      final stamped = await h.db
          .customSelect('SELECT warehouse_id, location_id FROM stock_movements WHERE location_id IS NOT NULL')
          .get();
      expect({for (final m in stamped) m.data['warehouse_id'] as int: m.data['location_id'] as int},
          {h.a1: fromBin, h.a2: toBin});
      expect(await h.stock(rice, h.a1), 6);
      expect(await h.stock(rice, h.a2), 4);
    });

    test('locations are resolved by GLOBAL id first (a stale local id is ignored)', () async {
      final r = await transfer(h.admin, {
        ...body(2, gid: 'trf-loc-0002'),
        'fromLocationId': 987654, // the client's local id: means nothing here
        'fromLocationGlobalId': await gidOf(fromBin),
        'toLocationGlobalId': await gidOf(toBin),
        'fromWarehouseGlobalId': (await h.db.getWarehouseById(h.a1))!.globalId,
        'toWarehouseGlobalId': (await h.db.getWarehouseById(h.a2))!.globalId,
      });
      expect(r.status, 200, reason: r.text);
      expect(await bondRow('trf-loc-0002'), {'from_location_id': fromBin, 'to_location_id': toBin});
    });

    test('a transfer without locations still works and stores none', () async {
      final r = await transfer(h.admin, body(1, gid: 'trf-loc-0003'));
      expect(r.status, 200, reason: r.text);
      expect(await bondRow('trf-loc-0003'), {'from_location_id': null, 'to_location_id': null});
    });

    test('location_warehouse_mismatch: a source location of another warehouse is refused', () async {
      for (final bad in [
        {'fromLocationId': toBin}, // belongs to the destination warehouse
        {'toLocationId': fromBin}, // belongs to the source warehouse
        {'fromLocationId': foreignBin},
      ]) {
        final r = await transfer(h.admin, {...body(4, gid: 'trf-bad-${bad.keys.single}${bad.values.single}'), ...bad});
        expect(r.status, 422, reason: '$bad ${r.text}');
        expect(r.error, 'location_warehouse_mismatch');
        expect(r.json['code'], 'location_warehouse_mismatch');
      }
      expect(await h.stock(rice, h.a1), 10);
      expect(await h.stock(rice, h.a2), 0);
      expect((await h.db.select(h.db.inventoryBonds).get()).where((b) => b.type == 'transfer'), isEmpty);
    });

    test('a per-line location of the wrong warehouse is refused; a right one is stored on the line', () async {
      final bad = await transfer(h.admin, {
        ...body(1),
        'items': [{'productId': rice, 'quantity': 1, 'locationId': toBin}],
      });
      expect([bad.status, bad.error], [422, 'location_warehouse_mismatch']);
      final ok = await transfer(h.admin, {
        ...body(1, gid: 'trf-line-0001'),
        'items': [{'productId': rice, 'quantity': 1, 'locationGlobalId': await gidOf(fromBin)}],
      });
      expect(ok.status, 200, reason: ok.text);
      expect(await h.stock(rice, h.a2), 1);
    });

    test('an inactive or unknown location is refused with its own code', () async {
      await h.db.deactivateWarehouseLocation(toBin);
      final inactive = await transfer(h.admin, {...body(1), 'toLocationId': toBin});
      expect([inactive.status, inactive.error], [422, 'location_inactive']);
      final unknown = await transfer(h.admin, {...body(1), 'toLocationGlobalId': 'no-such-location-gid'});
      expect([unknown.status, unknown.error], [422, 'location_not_found']);
      expect(await h.stock(rice, h.a1), 10);
    });

    test('a replay with the same globalId and locations moves the stock once', () async {
      final payload = {...body(3, gid: 'trf-loc-0004'), 'fromLocationId': fromBin, 'toLocationId': toBin};
      expect((await transfer(h.admin, payload)).status, 200);
      final replay = await transfer(h.admin, payload);
      expect(replay.status, 200, reason: replay.text);
      expect(await h.stock(rice, h.a1), 7);
      expect(await h.stock(rice, h.a2), 3);
    });

    test('with bins on, a source bin that holds too little is 409 insufficient_stock', () async {
      await h.db.setSetting('warehouse_bins_enabled', 'true');
      await h.db.customStatement(
          'INSERT INTO location_stock (product_id, warehouse_id, location_id, quantity) '
          'VALUES ($rice, ${h.a1}, $fromBin, 2)');
      final r = await transfer(h.admin, {...body(5, gid: 'trf-loc-0005'), 'fromLocationId': fromBin});
      expect([r.status, r.error], [409, 'insufficient_stock']);
      expect(await h.stock(rice, h.a1), 10);
    });
  });

  test('without inventory_transfer the call is refused; a warehouse phone never reaches the route', () async {
    expect((await transfer(h.clerk, body(1))).status, 403);
    final phone = await transfer(h.admin, body(1), device: 'wh-A');
    expect(phone.status, 403);
    expect(phone.error, 'device_scope');
    expect(await h.stock(rice, h.a1), 10);
  });
}
