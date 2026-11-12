// Inventory plan P2b — storage-location routes (server mode):
//   GET  /api/warehouses/<id>/locations            warehouses_view
//   POST /api/warehouse-locations                  warehouses_manage
//   PUT  /api/warehouse-locations/<id>             warehouses_manage
//   POST /api/warehouse-locations/<id>/deactivate  warehouses_manage
//   PUT  /api/products/<id>/locations              warehouses_manage
// Real middleware + real router on an in-memory database (WhHarness), called as
// a paired desktop (`pos` device).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';

import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int rice;

  setUp(() async {
    h = await WhHarness.create();
    rice = await h.product('RICE');
    await h.pairKind('pos-1', 'pos');
    for (final w in [h.a1, h.a2, h.b1]) {
      await h.db.customStatement(
          "UPDATE warehouses SET global_id = 'wh-gid-$w' WHERE id = $w");
      await h.db.createDefaultWarehouseLocation(w);
    }
  });
  tearDown(() => h.dispose());

  Future<WhReply> api(String method, String path,
          {int? user, Object? body, String? key}) =>
      h.call(method, path, user: user ?? h.admin, body: body, key: key, device: 'pos-1');

  Future<Map<String, dynamic>> create(Map<String, Object?> body, {int? wh}) async {
    final r = await api('POST', '/api/warehouse-locations',
        body: {'warehouseId': wh ?? h.a1, ...body});
    expect(r.status, 200, reason: r.text);
    return r.json;
  }

  Future<List<Map<String, dynamic>>> locations(int wh, {String query = ''}) async {
    final r = await api('GET', '/api/warehouses/$wh/locations$query');
    expect(r.status, 200, reason: r.text);
    return (r.json['locations'] as List).cast<Map<String, dynamic>>();
  }

  Future<int> countRows() async => (await h.db
          .customSelect('SELECT COUNT(*) AS c FROM warehouse_locations WHERE bin_code <> \'DEFAULT\'')
          .getSingle())
      .data['c'] as int;

  group('create / list / tree', () {
    test('a location is created with its fields and listed flat, DEFAULT first', () async {
      final made = await create({
        'code': 'A-01', 'name': 'ممر أ', 'notes': 'n', 'aisle': 'A', 'locationType': 'aisle',
      });
      expect(made['id'], isA<int>());
      expect(made['globalId'], isNotEmpty);
      final list = await locations(h.a1);
      expect(list.map((l) => l['code']), ['DEFAULT', 'A-01']);
      final a01 = list.last;
      expect(a01['name'], 'ممر أ');
      expect(a01['notes'], 'n');
      expect(a01['aisle'], 'A');
      expect(a01['locationType'], 'aisle');
      expect(a01['isActive'], true);
      expect(a01['isDefault'], false);
      expect(a01['warehouseId'], h.a1);
    });

    test('the tree nests children under their parent with depth', () async {
      final zone = await create({'code': 'Z1', 'locationType': 'zone'});
      final rack = await create({
        'code': 'R1', 'locationType': 'rack', 'parentGlobalId': zone['globalId'],
      });
      await create({'code': 'B1', 'locationType': 'bin', 'parentId': rack['id']});
      final tree = await locations(h.a1, query: '?format=tree');
      final z = tree.firstWhere((n) => n['code'] == 'Z1');
      expect(z['depth'], 1);
      final r = (z['children'] as List).single as Map<String, dynamic>;
      expect(r['code'], 'R1');
      expect(r['parentGlobalId'], zone['globalId']);
      final b = (r['children'] as List).single as Map<String, dynamic>;
      expect([b['code'], b['depth']], ['B1', 3]);
    });

    test('a client-minted globalId makes the create idempotent', () async {
      final first = await create({'code': 'G1', 'globalId': 'loc-gid-0001'});
      expect(first['globalId'], 'loc-gid-0001');
      final again = await api('POST', '/api/warehouse-locations',
          body: {'warehouseId': h.a1, 'code': 'G1', 'globalId': 'loc-gid-0001'});
      expect(again.status, 200, reason: again.text);
      expect(again.json['duplicate'], true);
      expect(again.json['id'], first['id']);
      expect(await countRows(), 1);
    });

    test('a replayed X-Idempotency-Key returns the first response and writes nothing twice', () async {
      final first = await api('POST', '/api/warehouse-locations',
          body: {'warehouseId': h.a1, 'code': 'K1'}, key: 'idem-key-0001');
      final replay = await api('POST', '/api/warehouse-locations',
          body: {'warehouseId': h.a1, 'code': 'K1'}, key: 'idem-key-0001');
      expect(replay.status, 200, reason: replay.text);
      expect(replay.json['replayed'], true);
      expect(replay.json['id'], first.json['id']);
      expect(await countRows(), 1);
    });

    test('the warehouse may be named by its globalId', () async {
      final gid = (await h.db.getWarehouseById(h.a2))!.globalId;
      final r = await api('POST', '/api/warehouse-locations',
          body: {'warehouseGlobalId': gid, 'code': 'W2'});
      expect(r.status, 200, reason: r.text);
      expect((await locations(h.a2)).map((l) => l['code']), contains('W2'));
    });

    test('active=1 hides a deactivated location', () async {
      final a = await create({'code': 'ACT'});
      await create({'code': 'OLD'});
      final old = (await locations(h.a1)).firstWhere((l) => l['code'] == 'OLD');
      expect((await api('POST', '/api/warehouse-locations/${old['id']}/deactivate')).status, 200);
      expect((await locations(h.a1, query: '?active=1')).map((l) => l['code']),
          ['DEFAULT', 'ACT']);
      expect((await locations(h.a1)).map((l) => l['code']), contains('OLD'));
      expect(a['id'], isA<int>());
    });
  });

  group('update', () {
    test('only the keys sent change; aisle/rack/shelf are kept', () async {
      final made = await create({'code': 'U1', 'aisle': 'A', 'rack': 'R', 'shelf': 'S', 'name': 'old'});
      final r = await api('PUT', '/api/warehouse-locations/${made['id']}',
          body: {'name': 'new', 'notes': 'memo'});
      expect(r.status, 200, reason: r.text);
      final row = (await locations(h.a1)).firstWhere((l) => l['code'] == 'U1');
      expect([row['name'], row['notes'], row['aisle'], row['rack'], row['shelf']],
          ['new', 'memo', 'A', 'R', 'S']);
    });

    test('a location is addressed by its globalId and can be re-parented / un-parented', () async {
      final zone = await create({'code': 'PZ', 'locationType': 'zone'});
      final bin = await create({'code': 'PB'});
      final to = await api('PUT', '/api/warehouse-locations/${bin['globalId']}',
          body: {'parentGlobalId': zone['globalId']});
      expect(to.status, 200, reason: to.text);
      var row = (await locations(h.a1)).firstWhere((l) => l['code'] == 'PB');
      expect(row['parentId'], zone['id']);
      final clear = await api('PUT', '/api/warehouse-locations/${bin['id']}', body: {'parentId': null});
      expect(clear.status, 200, reason: clear.text);
      row = (await locations(h.a1)).firstWhere((l) => l['code'] == 'PB');
      expect(row['parentId'], isNull);
    });

    test('isActive false deactivates and true re-activates', () async {
      final made = await create({'code': 'TOG'});
      await api('PUT', '/api/warehouse-locations/${made['id']}', body: {'isActive': false});
      expect((await locations(h.a1)).firstWhere((l) => l['code'] == 'TOG')['isActive'], false);
      await api('PUT', '/api/warehouse-locations/${made['id']}', body: {'isActive': true});
      expect((await locations(h.a1)).firstWhere((l) => l['code'] == 'TOG')['isActive'], true);
    });

    test('the DEFAULT bin is immutable and cannot be deactivated', () async {
      final def = (await locations(h.a1)).first;
      expect(def['isDefault'], true);
      final put = await api('PUT', '/api/warehouse-locations/${def['id']}', body: {'name': 'x'});
      expect([put.status, put.error], [422, 'location_default_immutable']);
      final off = await api('POST', '/api/warehouse-locations/${def['id']}/deactivate');
      expect([off.status, off.error], [422, 'location_default_immutable']);
    });

    test('an unknown location is 404 location_not_found', () async {
      final r = await api('PUT', '/api/warehouse-locations/999999', body: {'name': 'x'});
      expect([r.status, r.error], [404, 'location_not_found']);
      final d = await api('POST', '/api/warehouse-locations/no-such-gid/deactivate');
      expect([d.status, d.error], [404, 'location_not_found']);
    });
  });

  group('validation codes (422)', () {
    test('location_code_duplicate: same code (case-insensitive) in one warehouse; free in another', () async {
      await create({'code': 'DUP'});
      final dup = await api('POST', '/api/warehouse-locations', body: {'warehouseId': h.a1, 'code': 'dup'});
      expect([dup.status, dup.error], [422, 'location_code_duplicate']);
      expect(dup.json['code'], 'location_code_duplicate');
      final other = await api('POST', '/api/warehouse-locations', body: {'warehouseId': h.a2, 'code': 'DUP'});
      expect(other.status, 200, reason: other.text);
      expect(await countRows(), 2);
    });

    test('location_cycle: a location cannot move under its own descendant', () async {
      final zone = await create({'code': 'CZ', 'locationType': 'zone'});
      final rack = await create({'code': 'CR', 'locationType': 'rack', 'parentId': zone['id']});
      final r = await api('PUT', '/api/warehouse-locations/${zone['id']}', body: {'parentId': rack['id']});
      expect([r.status, r.error], [422, 'location_cycle']);
      final self = await api('PUT', '/api/warehouse-locations/${zone['id']}', body: {'parentId': zone['id']});
      expect([self.status, self.error], [422, 'location_cycle']);
    });

    test('location_warehouse_mismatch: a parent of another warehouse', () async {
      final foreign = await create({'code': 'F1', 'locationType': 'zone'}, wh: h.a2);
      final r = await api('POST', '/api/warehouse-locations',
          body: {'warehouseId': h.a1, 'code': 'C1', 'parentId': foreign['id']});
      expect([r.status, r.error], [422, 'location_warehouse_mismatch']);
      expect(await countRows(), 1);
    });

    test('location_has_stock: a location holding stock cannot be deactivated', () async {
      final bin = await create({'code': 'STK'});
      await h.db.customStatement(
          'INSERT INTO location_stock (product_id, warehouse_id, location_id, quantity) '
          'VALUES ($rice, ${h.a1}, ${bin['id']}, 3)');
      final r = await api('POST', '/api/warehouse-locations/${bin['id']}/deactivate');
      expect([r.status, r.error], [422, 'location_has_stock']);
      final viaPut = await api('PUT', '/api/warehouse-locations/${bin['id']}', body: {'isActive': false});
      expect([viaPut.status, viaPut.error], [422, 'location_has_stock']);
      expect((await locations(h.a1)).firstWhere((l) => l['code'] == 'STK')['isActive'], true);
    });

    test('a parent with active children cannot be deactivated', () async {
      final zone = await create({'code': 'HZ', 'locationType': 'zone'});
      await create({'code': 'HB', 'parentId': zone['id']});
      final r = await api('POST', '/api/warehouse-locations/${zone['id']}/deactivate');
      expect([r.status, r.error], [422, 'location_has_children']);
    });

    test('code required, bad type, bin as parent, unknown warehouse', () async {
      expect((await api('POST', '/api/warehouse-locations', body: {'warehouseId': h.a1, 'code': '  '})).error,
          'location_code_required');
      final badType = await api('POST', '/api/warehouse-locations',
          body: {'warehouseId': h.a1, 'code': 'T1', 'locationType': 'attic'});
      expect([badType.status, badType.error], [422, 'location_type_invalid']);
      final bin = await create({'code': 'LEAF', 'locationType': 'bin'});
      final underBin = await api('POST', '/api/warehouse-locations',
          body: {'warehouseId': h.a1, 'code': 'T2', 'parentId': bin['id']});
      expect([underBin.status, underBin.error], [422, 'location_invalid_parent']);
      final noWh = await api('POST', '/api/warehouse-locations', body: {'warehouseId': 99999, 'code': 'T3'});
      expect([noWh.status, noWh.error], [404, 'warehouse_not_found']);
    });
  });

  group('permissions and branch scope', () {
    /// A non-privileged user with exactly [codes], scoped to warehouses A1/A2.
    Future<int> userWith(String name, List<String> codes) async {
      final roleId = await h.db.insertRole(name: 'role-$name');
      final ids = <int>[
        for (final c in codes)
          (await (h.db.select(h.db.permissions)..where((p) => p.code.equals(c))).getSingle()).id,
      ];
      await h.db.setRolePermissions(roleId, ids);
      final id = await h.db.into(h.db.users).insert(UsersCompanion.insert(
          username: name, passwordHash: 'x', displayName: name, roleId: Value(roleId)));
      for (final w in [h.a1, h.a2]) {
        await h.db.into(h.db.userWarehouseAccess)
            .insert(UserWarehouseAccessCompanion.insert(userId: id, warehouseId: w));
      }
      return id;
    }

    Future<int> viewOnlyUser() => userWith('viewer', ['warehouses_view']);

    test('401 without a session token on every route', () async {
      for (final (method, path) in [
        ('GET', '/api/warehouses/${h.a1}/locations'),
        ('POST', '/api/warehouse-locations'),
        ('PUT', '/api/warehouse-locations/1'),
        ('POST', '/api/warehouse-locations/1/deactivate'),
        ('PUT', '/api/products/$rice/locations'),
      ]) {
        final res = await h.app(Request(method, Uri.parse('http://lan$path'),
            headers: {
              'authorization': 'Bearer ${h.tokens['pos-1']}',
              'x-device-id': 'pos-1',
              'x-idempotency-key': 'no-session-key-1',
            },
            body: method == 'GET' ? null : '{}'));
        expect(res.statusCode, 401, reason: '$method $path');
      }
    });

    test('403 for a user without warehouses_view / warehouses_manage', () async {
      // the stock manager has inventory rights but neither warehouse permission
      expect((await api('GET', '/api/warehouses/${h.a1}/locations', user: h.manager)).status, 403);
      for (final (method, path) in [
        ('POST', '/api/warehouse-locations'),
        ('PUT', '/api/warehouse-locations/1'),
        ('POST', '/api/warehouse-locations/1/deactivate'),
        ('PUT', '/api/products/$rice/locations'),
      ]) {
        final r = await api(method, path, user: h.manager, body: {'warehouseId': h.a1, 'code': 'X'});
        expect(r.status, 403, reason: '$method $path ${r.text}');
        expect(r.text, contains('warehouses_manage'));
      }
      expect(await countRows(), 0);
    });

    test('warehouses_view reads but cannot write', () async {
      final viewer = await viewOnlyUser();
      await create({'code': 'V1'});
      final list = await api('GET', '/api/warehouses/${h.a1}/locations', user: viewer);
      expect(list.status, 200, reason: list.text);
      final w = await api('POST', '/api/warehouse-locations',
          user: viewer, body: {'warehouseId': h.a1, 'code': 'V2'});
      expect(w.status, 403, reason: w.text);
      expect(w.text, contains('warehouses_manage'));
    });

    test('a user whose warehouse scope excludes the warehouse gets 403 warehouse_scope', () async {
      final scoped = await userWith('scoped', ['warehouses_view', 'warehouses_manage']);
      final read = await api('GET', '/api/warehouses/${h.b1}/locations', user: scoped);
      expect([read.status, read.error], [403, 'warehouse_scope']);
      final write = await api('POST', '/api/warehouse-locations',
          user: scoped, body: {'warehouseId': h.b1, 'code': 'B'});
      expect([write.status, write.error], [403, 'warehouse_scope']);
      expect(await countRows(), 0);
      // inside the scope it works, and a system admin (unrestricted) may reach B1
      final inside = await api('POST', '/api/warehouse-locations',
          user: scoped, body: {'warehouseId': h.a2, 'code': 'B'});
      expect(inside.status, 200, reason: inside.text);
      final admin = await api('POST', '/api/warehouse-locations', body: {'warehouseId': h.b1, 'code': 'B'});
      expect(admin.status, 200, reason: admin.text);
    });

    test('scope also guards edit, deactivate and product assignment of a foreign warehouse', () async {
      final scoped = await userWith('scoped2', ['warehouses_view', 'warehouses_manage']);
      final foreign = await create({'code': 'FB'}, wh: h.b1);
      expect((await api('PUT', '/api/warehouse-locations/${foreign['id']}',
              user: scoped, body: {'name': 'x'})).error,
          'warehouse_scope');
      expect((await api('POST', '/api/warehouse-locations/${foreign['id']}/deactivate', user: scoped)).error,
          'warehouse_scope');
      final assign = await api('PUT', '/api/products/$rice/locations', user: scoped, body: {
        'warehouseId': h.b1,
        'locations': [{'locationId': foreign['id']}],
      });
      expect([assign.status, assign.error], [403, 'warehouse_scope']);
    });

    test('a warehouse phone never reaches these routes (device_scope)', () async {
      final r = await h.call('POST', '/api/warehouse-locations',
          user: h.admin, body: {'warehouseId': h.a1, 'code': 'P'});
      expect([r.status, r.error], [403, 'device_scope']);
    });
  });

  group('PUT /api/products/<id>/locations', () {
    Future<List<Map<String, dynamic>>> assigned(int wh) async =>
        (await h.db.productLocations(rice, warehouseId: wh))
            .map((r) => {'code': r['bin_code'], 'primary': r['is_primary'] == 1})
            .toList();

    test('assigns locations, first is primary, replace semantics', () async {
      final a = await create({'code': 'PA'});
      final b = await create({'code': 'PB2'});
      final c = await create({'code': 'PC'});
      var r = await api('PUT', '/api/products/$rice/locations', body: {
        'warehouseId': h.a1,
        'locations': [
          {'locationId': a['id']},
          {'locationGlobalId': b['globalId']},
        ],
      });
      expect(r.status, 200, reason: r.text);
      expect(await assigned(h.a1), [
        {'code': 'PA', 'primary': true},
        {'code': 'PB2', 'primary': false},
      ]);
      expect((r.json['locations'] as List).length, 2);
      // replace: drop PA, add PC as the explicit primary
      r = await api('PUT', '/api/products/$rice/locations', body: {
        'warehouseId': h.a1,
        'locations': [
          {'locationId': b['id']},
          {'locationId': c['id'], 'isPrimary': true},
        ],
      });
      expect(r.status, 200, reason: r.text);
      expect(await assigned(h.a1), [
        {'code': 'PC', 'primary': true},
        {'code': 'PB2', 'primary': false},
      ]);
      // empty list clears
      r = await api('PUT', '/api/products/$rice/locations',
          body: {'warehouseId': h.a1, 'locations': []});
      expect(r.status, 200, reason: r.text);
      expect(await assigned(h.a1), isEmpty);
    });

    test('the product may be named by globalId and the warehouse too', () async {
      final a = await create({'code': 'GP'});
      final product = await h.db.getProductById(rice);
      final wh = await h.db.getWarehouseById(h.a1);
      final r = await api('PUT', '/api/products/${product!.globalId}/locations', body: {
        'warehouseGlobalId': wh!.globalId,
        'locations': [{'locationGlobalId': a['globalId'], 'isPrimary': true}],
      });
      expect(r.status, 200, reason: r.text);
      expect(await assigned(h.a1), [{'code': 'GP', 'primary': true}]);
    });

    test('location_warehouse_mismatch: a location of another warehouse is refused, nothing changes', () async {
      final mine = await create({'code': 'OK1'});
      final foreign = await create({'code': 'FOR'}, wh: h.a2);
      await api('PUT', '/api/products/$rice/locations', body: {
        'warehouseId': h.a1, 'locations': [{'locationId': mine['id']}],
      });
      final r = await api('PUT', '/api/products/$rice/locations', body: {
        'warehouseId': h.a1,
        'locations': [{'locationId': foreign['id']}],
      });
      expect([r.status, r.error], [422, 'location_warehouse_mismatch']);
      expect(await assigned(h.a1), [{'code': 'OK1', 'primary': true}],
          reason: 'the failed replace rolled back');
    });

    test('the DEFAULT bin is not assignable; locations are required; unknown product is 404', () async {
      final def = (await locations(h.a1)).first;
      final r = await api('PUT', '/api/products/$rice/locations', body: {
        'warehouseId': h.a1, 'locations': [{'locationId': def['id']}],
      });
      expect([r.status, r.error], [422, 'location_default_not_assignable']);
      final missing = await api('PUT', '/api/products/$rice/locations', body: {'warehouseId': h.a1});
      expect([missing.status, missing.error], [422, 'locations_required']);
      final noProduct = await api('PUT', '/api/products/987654/locations',
          body: {'warehouseId': h.a1, 'locations': []});
      expect([noProduct.status, noProduct.error], [404, 'product_not_found']);
    });

    test('a replayed idempotency key does not re-run the assignment', () async {
      final a = await create({'code': 'IDEM'});
      final body = {'warehouseId': h.a1, 'locations': [{'locationId': a['id']}]};
      await api('PUT', '/api/products/$rice/locations', body: body, key: 'assign-key-0001');
      await api('PUT', '/api/products/$rice/locations',
          body: {'warehouseId': h.a1, 'locations': []}, key: 'clear-key-0001');
      final replay = await api('PUT', '/api/products/$rice/locations', body: body, key: 'assign-key-0001');
      expect(replay.json['replayed'], true);
      expect(await assigned(h.a1), isEmpty, reason: 'the replay returned the cache, it did not re-assign');
    });
  });

  test('every error response is JSON with a stable code', () async {
    final r = await api('POST', '/api/warehouse-locations', body: {'warehouseId': h.a1, 'code': ''});
    final parsed = jsonDecode(r.text) as Map<String, dynamic>;
    expect(parsed.keys, containsAll(['success', 'error', 'code', 'message']));
    expect(parsed['success'], false);
    expect(parsed['code'], parsed['error']);
  });
}

