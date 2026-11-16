import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show ProductSearchIndex;
import 'package:shelf/shelf.dart';

import '../../../data/database/database.dart';

/// Identity-only pages: no stale stock or blind-count quantities go offline.
Future<Response> warehouseItemCatalog(AppDatabase db, Request request) async {
  final after = int.tryParse(request.requestedUri.queryParameters['afterId'] ?? '0');
  if (after == null || after < 0) {
    return Response(400, body: jsonEncode({'error': 'bad_request'}));
  }
  final products = await (db.select(db.products)
    ..where((p) => p.isActive.equals(true) & p.id.isBiggerThanValue(after))
    ..orderBy([(p) => OrderingTerm.asc(p.id)])
    ..limit(200)).get();
  return Response.ok(jsonEncode({
    'items': [for (final p in products)
      {'id': p.id, 'code': p.code, 'barcode': p.barcode, 'name': p.name}],
    'nextAfterId': products.length == 200 ? products.last.id : null,
  }), headers: {'content-type': 'application/json; charset=utf-8'});
}

Future<List<Party>> searchWarehouseSuppliers(AppDatabase db, String query) async {
  final suppliers = await (db.select(db.parties)
    ..where((p) => p.isSupplier.equals(true) & p.isActive.equals(true) & p.deletedAt.isNull())
    ..orderBy([(p) => OrderingTerm.asc(p.name)])).get();
  if (query.isEmpty) return suppliers.take(20).toList();
  return ProductSearchIndex<Party>(suppliers, name: (p) => p.name,
    code: (p) => p.code ?? '', barcodes: (p) => [if (p.phone != null) p.phone!],
  ).search(query, limit: 20);
}

Future<List<Product>> searchWarehouseItems(AppDatabase db, String query) async {
  final products = await (db.select(db.products)
    ..where((p) => p.isActive.equals(true))).get();
  return ProductSearchIndex<Product>(products, name: (p) => p.name,
    code: (p) => p.code, barcodes: (p) => [if (p.barcode != null) p.barcode!],
  ).search(query, limit: 20);
}
