// Inventory plan P2b — `POST/PUT /api/warehouses` carry the whole warehouse card:
// type, costCenterId (used to stay in the client's local DB only), code,
// address, notes, isActive.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/wh_api_harness.dart';

void main() {
  late WhHarness h;
  late int costCenter;

  setUp(() async {
    h = await WhHarness.create();
    await h.pairKind('pos-1', 'pos');
    await h.db.customStatement(
        "INSERT INTO cost_centers (code, name) VALUES ('CC1', 'Main CC')");
    costCenter = (await h.db.customSelect('SELECT id FROM cost_centers').getSingle()).data['id'] as int;
  });
  tearDown(() => h.dispose());

  Future<WhReply> api(String method, String path, Object body, {int? user}) =>
      h.call(method, path, user: user ?? h.admin, body: body, device: 'pos-1');

  Future<Map<String, Object?>> row(int id) async => (await h.db
          .customSelect('SELECT name, type, cost_center_id, code, address, notes, is_active, branch_id '
              'FROM warehouses WHERE id = $id')
          .getSingle())
      .data
      .cast<String, Object?>();

  test('POST stores type, cost centre, code, address, notes and isActive', () async {
    final r = await api('POST', '/api/warehouses', {
      'name': 'Raw store', 'branchId': h.branchA, 'globalId': 'wh-new-gid-01',
      'type': 'raw_materials', 'costCenterId': costCenter,
      'code': ' RM1 ', 'address': 'Gate 3', 'notes': 'cold', 'isActive': false,
    });
    expect(r.status, 200, reason: r.text);
    final saved = await row(r.json['id'] as int);
    expect(saved['name'], 'Raw store');
    expect(saved['type'], 'raw_materials');
    expect(saved['cost_center_id'], costCenter);
    expect(saved['code'], 'RM1', reason: 'trimmed');
    expect(saved['address'], 'Gate 3');
    expect(saved['notes'], 'cold');
    expect(saved['is_active'], 0);
    expect(saved['branch_id'], h.branchA);
  });

  test('POST without the new fields keeps the defaults (old clients)', () async {
    final r = await api('POST', '/api/warehouses', {'name': 'Plain', 'branchId': h.branchA});
    expect(r.status, 200, reason: r.text);
    final saved = await row(r.json['id'] as int);
    expect([saved['type'], saved['code'], saved['address'], saved['notes'], saved['is_active']],
        ['general', null, null, null, 1]);
  });

  test('PUT changes only the keys sent', () async {
    final id = h.a1;
    final r = await api('PUT', '/api/warehouses/$id', {
      'type': 'retail', 'costCenterId': costCenter, 'code': 'A1', 'address': 'Dock', 'notes': 'n',
    });
    expect(r.status, 200, reason: r.text);
    var saved = await row(id);
    expect([saved['name'], saved['type'], saved['cost_center_id'], saved['code'], saved['address'], saved['notes']],
        ['A-main', 'retail', costCenter, 'A1', 'Dock', 'n']);
    // a name-only edit leaves the card untouched; null clears the cost centre
    await api('PUT', '/api/warehouses/$id', {'name': 'Renamed', 'costCenterId': null});
    saved = await row(id);
    expect([saved['name'], saved['type'], saved['code'], saved['cost_center_id']],
        ['Renamed', 'retail', 'A1', null]);
    // deactivate / re-activate
    await api('PUT', '/api/warehouses/$id', {'isActive': false});
    expect((await row(id))['is_active'], 0);
    await api('PUT', '/api/warehouses/$id', {'isActive': true});
    expect((await row(id))['is_active'], 1);
  });

  test('an empty type is ignored (the column is NOT NULL) and an empty code clears it', () async {
    await api('PUT', '/api/warehouses/${h.a1}', {'type': 'retail', 'code': 'X1'});
    final r = await api('PUT', '/api/warehouses/${h.a1}', {'type': '  ', 'code': ''});
    expect(r.status, 200, reason: r.text);
    final saved = await row(h.a1);
    expect([saved['type'], saved['code']], ['retail', null]);
  });

  test('warehouse_code_duplicate: 422 on create and edit, case-insensitive; own code is fine', () async {
    await api('PUT', '/api/warehouses/${h.a1}', {'code': 'MAIN'});
    final dupPost = await api('POST', '/api/warehouses', {'name': 'Dup', 'code': 'main'});
    expect([dupPost.status, dupPost.error], [422, 'warehouse_code_duplicate']);
    final dupPut = await api('PUT', '/api/warehouses/${h.a2}', {'code': 'Main'});
    expect([dupPut.status, dupPut.error], [422, 'warehouse_code_duplicate']);
    expect((await row(h.a2))['code'], isNull);
    final own = await api('PUT', '/api/warehouses/${h.a1}', {'code': 'MAIN', 'notes': 'same code, own row'});
    expect(own.status, 200, reason: own.text);
    expect(jsonDecode(dupPost.text)['code'], 'warehouse_code_duplicate');
  });

  test('setDefault / unsetDefault still work and do not touch the card', () async {
    await api('PUT', '/api/warehouses/${h.a2}', {'type': 'retail', 'code': 'A2'});
    expect((await api('PUT', '/api/warehouses/${h.a2}', {'setDefault': true})).status, 200);
    final saved = await row(h.a2);
    expect([saved['type'], saved['code']], ['retail', 'A2']);
  });

  test('without warehouses_manage the write is 403 and nothing changes', () async {
    final r = await api('PUT', '/api/warehouses/${h.a1}', {'type': 'retail'}, user: h.manager);
    expect(r.status, 403, reason: r.text);
    expect((await row(h.a1))['type'], 'general');
  });
}
