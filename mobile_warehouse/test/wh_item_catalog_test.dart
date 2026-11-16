import 'dart:convert';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_warehouse/store/wh_item_catalog.dart';
import 'package:picpos_warehouse/store/purchase_catalog_search.dart';
import 'package:picpos_warehouse/widgets/item_suggest.dart';

void main() {
  test('paged identities survive restart; Arabic suggestions are immediate offline without stock', () async {
    final store = MemoryLocalStore();
    var offline = false;
    final transport = FakeTransport(TransportKind.lan, handler: (request) {
      if (offline) throw ApiError.network(StateError('offline'));
      if (request.query['catalog'] == '1') {
        final after = request.query['afterId'];
        return ApiResponse(200, jsonEncode({
          'items': [if (after == '0')
            {'id': 1, 'code': 'ITEM-123', 'barcode': '6221234567890', 'name': 'أَلْبَان مَدْرَسَة'}
          else {'id': 2, 'code': 'P-2', 'barcode': null, 'name': 'جبنة'}],
          'nextAfterId': after == '0' ? 1 : null,
        }));
      }
      return const ApiResponse(200, '{"items":[]}');
    });
    final client = WarehouseLanClient(transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'wh', deviceToken: 'token', sessionToken: 'session'));
    await WhItemCatalog(store).refresh(client);
    expect(transport.requests.map((r) => r.query['afterId']), ['0', '1']);
    final restored = WhItemCatalog(store);
    await restored.restore();
    offline = true;
    for (final query in ['البان مدرسه', 'TEM-١٢', '٢٣٤٥']) {
      final matches = await restored.search(client, query);
      expect(matches.map((p) => p.id), [1], reason: query);
      expect(matches.single.stock, isEmpty);
    }
    final engine = ItemSuggestEngine(search: (q) => restored.search(client, q),
      localItems: () => restored.items);
    addTearDown(engine.dispose);
    engine.onText('البان');
    expect(engine.items.map((p) => p.id), [1], reason: 'no debounce or network wait');
    expect(engine.fromCache, isTrue);
    await store.clear();
    restored.invalidate();
    await restored.restore();
    expect(restored.items, isEmpty);
  });

  test('purchase identity hits load authoritative expiry, tax and cost before use', () async {
    final transport = FakeTransport(TransportKind.lan, handler: (_) => const ApiResponse(200,
      '{"items":[{"id":7,"code":"MILK-7","name":"أَلْبَان","trackExpiry":true,"taxRate":16,"lastCost":"6.000"}]}'));
    final client = WarehouseLanClient(transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'wh', deviceToken: 'token', sessionToken: 'session'));
    final hits = purchaseCatalogMatches([const WhItem(id: 7, code: 'MILK-7',
      barcode: null, name: 'أَلْبَان', stock: [])], {}, 'البان');
    expect(hits, hasLength(1));
    expect(hits.single.lastCost, isNull);
    final hydrated = await purchaseCatalogDetails(client, hits.single);
    expect(hydrated.trackExpiry, isTrue);
    expect(hydrated.taxRate, 16);
    expect(hydrated.lastCost, '6.000');
    expect(transport.requests.single.query['q'], 'MILK-7');
  });

  test('a catalog response arriving after unpair cannot repopulate storage', () async {
    final pending = Completer<ApiResponse>();
    final transport = FakeTransport(TransportKind.lan, handler: (_) => pending.future);
    final client = WarehouseLanClient(transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'wh', deviceToken: 'token', sessionToken: 'session'));
    final store = MemoryLocalStore();
    final catalog = WhItemCatalog(store);
    final download = catalog.refresh(client);
    await catalog.clear();
    pending.complete(const ApiResponse(200,
      '{"items":[{"id":1,"code":"P1","name":"Milk"}],"nextAfterId":null}'));
    await download;
    expect(catalog.items, isEmpty);
    final restored = WhItemCatalog(store);
    await restored.restore();
    expect(restored.items, isEmpty);
  });

  test('catalog access refusal is not converted into offline success', () async {
    final transport = FakeTransport(TransportKind.lan, handler: (_) =>
      throw const ApiError(kind: ApiErrorKind.forbidden, code: 'permission_denied', status: 403));
    final client = WarehouseLanClient(transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(deviceId: 'wh', deviceToken: 'token', sessionToken: 'session'));
    await expectLater(WhItemCatalog(MemoryLocalStore()).search(client, 'حليب'), throwsA(isA<ApiError>()));
    final engine = ItemSuggestEngine(search: (q) => client.searchItems(q),
      localItems: () => [const WhItem(id: 1, code: 'P1', barcode: null, name: 'حليب', stock: [])]);
    addTearDown(engine.dispose);
    await engine.flush('حليب');
    expect(engine.items, isEmpty, reason: 'permission denial must not become cached success');
    expect(engine.fromCache, isFalse);
  });
}
