import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_read_handlers.dart';
import 'package:picpos_erp/services/api/m1_wh/wh_item_catalog.dart';
import 'package:shelf/shelf.dart';

import 'qa_world.dart';

void main() {
  test('warehouse supplier search normalizes Arabic names and phone digits', () async {
    final world = await QaWorld.create();
    addTearDown(world.dispose);
    final db = world.db;
    final supplier = await db.into(db.parties).insert(PartiesCompanion.insert(
      name: 'أَمَانَة', phone: const Value('0791234567'),
      isSupplier: const Value(true)));
    await db.into(db.parties).insert(PartiesCompanion.insert(
      name: 'أَمَانَة محذوفة', isSupplier: const Value(true), isActive: const Value(false)));
    for (final query in ['امانه', '٧٩١٢٣']) {
      expect((await searchWarehouseSuppliers(db, query)).map((p) => p.id), [supplier], reason: query);
    }
  });

  test('warehouse catalog pages identities only; normalized text includes unseen products', () async {
    final world = await QaWorld.create();
    addTearDown(world.dispose);
    final db = world.db;
    await world.w.grant('inventory_view');
    await world.w.grant('warehouse_mobile_access');
    for (var i = 0; i < 205; i++) {
      await db.into(db.products).insert(ProductsCompanion.insert(
        code: 'CAT-$i', name: i == 204 ? 'أَلْبَان مَدْرَسَة' : 'Item $i',
        barcode: Value('62212345$i'), costPrice: const Value(99)));
    }
    final api = WhApi(db);
    Request request(String query, {int? user}) => Request('GET',
      Uri.parse('http://qa/api/m1/wh/items?$query'), context: {
        'lanDeviceKind': 'warehouse', 'lanDeviceBranchId': 1,
        if (user != null) 'urs.userId': user,
      });
    final denied = await api.items(request('catalog=1'));
    expect(denied.statusCode, 401);
    final firstResponse = await api.items(request('catalog=1', user: world.w.userId));
    expect(firstResponse.statusCode, 200);
    final first = jsonDecode(await firstResponse.readAsString()) as Map;
    expect(first['items'], hasLength(200));
    final secondResponse = await api.items(request('catalog=1&afterId=${first['nextAfterId']}', user: world.w.userId));
    final second = jsonDecode(await secondResponse.readAsString()) as Map;
    expect(second['items'], hasLength(5));
    expect(second['nextAfterId'], isNull);
    final identities = [...first['items'] as List, ...second['items'] as List].cast<Map>();
    expect(identities.map((p) => p['id']).toSet(), hasLength(205));
    for (final identity in identities) {
      expect(identity.keys.toSet(), {'id', 'code', 'barcode', 'name'});
    }
    final search = await api.items(request('q=${Uri.encodeQueryComponent('البان مدرسه')}', user: world.w.userId));
    expect(search.statusCode, 200);
    final found = (jsonDecode(await search.readAsString()) as Map)['items'] as List;
    expect((found.single as Map)['code'], 'CAT-204');
    final invalid = await api.items(request('catalog=1&afterId=-1', user: world.w.userId));
    expect(invalid.statusCode, 400);
  });
}
