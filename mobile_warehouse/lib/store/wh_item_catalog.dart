import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';

/// Only product identities persist. Quantities must come from a live scoped read.
class WhItemCatalog {
  WhItemCatalog(this.store);
  final LocalStore store;
  static const _key = 'wh.itemCatalog.v1';
  List<WhItem> items = const [];
  bool _fresh = false;
  bool lastSearchWasOffline = false;
  int _generation = 0;
  Future<void>? _refreshing;

  Future<void> restore() async {
    final saved = await store.getKv(_key);
    items = saved == null ? const [] : [for (final row in jsonDecode(saved) as List)
      WhItem.fromJson((row as Map).cast<String, Object?>())];
  }

  Future<void> refresh(WarehouseLanClient client, {String path = WhPaths.items}) =>
      _refreshing ??= _download(client, path).whenComplete(() => _refreshing = null);

  Future<void> _download(WarehouseLanClient client, String path) async {
    final generation = _generation;
    final catalog = await client.itemCatalog(path: path);
    if (generation != _generation) return;
    await store.setKv(_key, jsonEncode([for (final p in catalog)
      {'id': p.id, 'name': p.name, 'code': p.code, 'barcode': p.barcode}]));
    if (generation != _generation) { await store.setKv(_key, null); return; }
    items = catalog;
    _fresh = true;
  }

  Future<List<WhItem>> search(WarehouseLanClient client, String query) async {
    lastSearchWasOffline = false;
    try {
      if (!_fresh) await refresh(client);
      return await client.searchItems(query);
    } on ApiError catch (error) {
      if (error.kind != ApiErrorKind.network && error.kind != ApiErrorKind.unavailable) rethrow;
      lastSearchWasOffline = true;
      return ProductSearchIndex<WhItem>(items, name: (p) => p.name,
        code: (p) => p.code, barcodes: (p) => [if (p.barcode != null) p.barcode!],
      ).search(query, limit: 20);
    }
  }

  void invalidate() { _generation++; items = const []; _fresh = false; }

  Future<void> clear() async {
    invalidate();
    await store.setKv(_key, null);
  }
}
