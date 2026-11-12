// Product API contract for nameEn / brand / reorderPoint (real router, in-memory
// SQLite): create/update/list/lookup carry the fields, absent keys leave stored
// values untouched, explicit null clears, invalid values answer 422 and write
// nothing. Plus the pull regression: a server value survives a products pull
// from an older server, and an edit made through the client write path
// propagates server -> pull -> client.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/sync/strategies/product_sync_strategy.dart';

void main() {
  late AppDatabase db;
  late shelf.Handler router;

  setUp(() {
    db = AppDatabase.forTesting();
    router = ApiHandler(db).buildRouter().call;
  });

  tearDown(() => db.close());

  Future<shelf.Response> call(String method, String path, [Map<String, dynamic>? body]) =>
      Future.sync(() => router(shelf.Request(
            method,
            Uri.parse('http://localhost$path'),
            context: {ApiUserCtx.userIdKey: 1}, // admin
            body: body == null ? null : jsonEncode(body),
            headers: {'content-type': 'application/json'},
          )));

  Future<Map<String, dynamic>> json(shelf.Response r) async =>
      jsonDecode(await r.readAsString()) as Map<String, dynamic>;

  Future<Map<String, dynamic>> listed(String code) async {
    final r = await call('GET', '/api/products');
    expect(r.statusCode, 200);
    final rows = ((await json(r))['products'] as List).cast<Map<String, dynamic>>();
    return rows.singleWhere((p) => p['code'] == code);
  }

  Future<int> create(Map<String, dynamic> extra, {String code = 'E-1'}) async {
    final r = await call('POST', '/api/products', {
      'code': code,
      'name': 'صنف',
      'salePrice': 10,
      'costPrice': 5,
      ...extra,
    });
    final body = jsonDecode(await r.readAsString()) as Map<String, dynamic>;
    expect(r.statusCode, 200, reason: '$body');
    return body['serverId'] as int;
  }

  Future<Product> row(int id) =>
      (db.select(db.products)..where((t) => t.id.equals(id))).getSingle();

  group('create', () {
    test('stores the fields and the list returns them', () async {
      final id = await create({'nameEn': ' Item ', 'brand': 'Acme', 'reorderPoint': 4});
      final r = await row(id);
      expect((r.nameEn, r.brand, r.reorderPoint), ('Item', 'Acme', 4.0));
      final p = await listed('E-1');
      expect(p['nameEn'], 'Item');
      expect(p['brand'], 'Acme');
      expect(p['reorderPoint'], 4);
    });

    test('older client (no keys) -> nulls', () async {
      await create({});
      final p = await listed('E-1');
      expect(p['nameEn'], isNull);
      expect(p['brand'], isNull);
      expect(p['reorderPoint'], isNull);
    });

    test('barcode lookup payload includes the fields', () async {
      await create({'barcode': '6291', 'nameEn': 'Lookup', 'brand': 'B', 'reorderPoint': 1});
      final r = await call('GET', '/api/products/barcode?barcode=6291');
      expect(r.statusCode, 200);
      final prod = (await json(r))['product'] as Map<String, dynamic>;
      expect((prod['nameEn'], prod['brand'], prod['reorderPoint']), ('Lookup', 'B', 1));
    });

    test('updated-since feed includes the fields', () async {
      await create({'nameEn': 'Feed', 'reorderPoint': 2});
      final r = await call('GET', '/api/products/updated?since=2000-01-01T00:00:00Z');
      expect(r.statusCode, 200);
      final p = ((await json(r))['products'] as List).single as Map<String, dynamic>;
      expect((p['nameEn'], p['reorderPoint']), ('Feed', 2));
    });

    for (final bad in <Map<String, dynamic>>[
      {'brand': 'x' * 101},
      {'reorderPoint': -0.5},
      {'reorderPoint': 'abc'},
      {'nameEn': 5},
    ]) {
      test('invalid $bad -> 422 and nothing written', () async {
        final r = await call('POST', '/api/products', {
          'code': 'BAD', 'name': 'x', 'salePrice': 1, 'costPrice': 1, ...bad,
        });
        expect(r.statusCode, 422);
        expect((await json(r))['field'], isNotNull);
        expect(await db.select(db.products).get(), isEmpty);
      });
    }

    test('brand of exactly 100 characters is accepted', () async {
      final id = await create({'brand': 'x' * 100});
      expect((await row(id)).brand, 'x' * 100);
    });
  });

  group('update', () {
    test('absent keys leave stored values untouched', () async {
      final id = await create({'nameEn': 'Keep', 'brand': 'Acme', 'reorderPoint': 4});
      final r = await call('PUT', '/api/products/$id', {'name': 'اسم جديد'});
      expect(r.statusCode, 200);
      final after = await row(id);
      expect(after.name, 'اسم جديد');
      expect((after.nameEn, after.brand, after.reorderPoint), ('Keep', 'Acme', 4.0));
    });

    test('present keys write; null / blank clear', () async {
      final id = await create({'nameEn': 'Old', 'brand': 'Acme', 'reorderPoint': 4});
      var r = await call('PUT', '/api/products/$id', {'nameEn': 'New', 'reorderPoint': '2.5'});
      expect(r.statusCode, 200);
      var after = await row(id);
      expect((after.nameEn, after.brand, after.reorderPoint), ('New', 'Acme', 2.5));

      r = await call('PUT', '/api/products/$id',
          {'nameEn': '  ', 'brand': null, 'reorderPoint': null});
      expect(r.statusCode, 200);
      after = await row(id);
      expect((after.nameEn, after.brand, after.reorderPoint), (null, null, null));
    });

    test('an extras-only update bumps updated_at so pulls pick it up', () async {
      final id = await create({});
      final before = (await row(id)).updatedAt;
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await call('PUT', '/api/products/$id', {'brand': 'Later'});
      expect((await row(id)).updatedAt.isAfter(before), isTrue);
    });

    test('invalid values -> 422, stored values unchanged', () async {
      final id = await create({'brand': 'Acme', 'reorderPoint': 4});
      for (final bad in <Map<String, dynamic>>[
        {'brand': 'x' * 101},
        {'reorderPoint': -1},
        {'reorderPoint': 'NaN'},
      ]) {
        final r = await call('PUT', '/api/products/$id', {'name': 'زائف', ...bad});
        expect(r.statusCode, 422, reason: '$bad');
      }
      final after = await row(id);
      expect((after.name, after.brand, after.reorderPoint), ('صنف', 'Acme', 4.0));
    });
  });

  group('pull', () {
    test('server value survives a pull from an older server; new values apply', () async {
      final id = await create({'nameEn': 'Server', 'brand': 'Acme', 'reorderPoint': 4});
      final client = AppDatabase.forTesting();
      addTearDown(client.close);
      final feed = await json(await call('GET', '/api/products'));
      await ProductSyncStrategy(client).syncFromJson(feed);
      var c = await (client.select(client.products)..where((t) => t.code.equals('E-1'))).getSingle();
      expect((c.nameEn, c.brand, c.reorderPoint), ('Server', 'Acme', 4.0));

      // Older server omits the keys -> the local values are NOT wiped.
      final legacy = {
        'products': [
          for (final p in (feed['products'] as List).cast<Map<String, dynamic>>())
            Map<String, dynamic>.from(p)
              ..remove('nameEn')
              ..remove('brand')
              ..remove('reorderPoint'),
        ],
      };
      await ProductSyncStrategy(client).syncFromJson(legacy);
      c = await (client.select(client.products)..where((t) => t.code.equals('E-1'))).getSingle();
      expect((c.nameEn, c.brand, c.reorderPoint), ('Server', 'Acme', 4.0));

      // A server-side change (and a server-side clear) overwrite the client.
      await call('PUT', '/api/products/$id', {'nameEn': 'Server2', 'brand': null});
      await ProductSyncStrategy(client).syncFromJson(await json(await call('GET', '/api/products')));
      c = await (client.select(client.products)..where((t) => t.code.equals('E-1'))).getSingle();
      expect((c.nameEn, c.brand, c.reorderPoint), ('Server2', null, 4.0));
    });

    test('an edit sent through the write path (payload) propagates server -> pull -> client', () async {
      final id = await create({'nameEn': 'Old'});
      final client = AppDatabase.forTesting();
      addTearDown(client.close);
      await ProductSyncStrategy(client)
          .syncFromJson(await json(await call('GET', '/api/products')));

      // The exact key set ProductsController.updateProduct sends.
      final r = await call('PUT', '/api/products/$id', {
        'code': 'E-1',
        'name': 'صنف',
        'nameEn': 'Edited',
        'brand': 'NewBrand',
        'reorderPoint': 9.0,
      });
      expect(r.statusCode, 200);
      await ProductSyncStrategy(client)
          .syncFromJson(await json(await call('GET', '/api/products')));
      final c = await (client.select(client.products)..where((t) => t.code.equals('E-1'))).getSingle();
      expect((c.nameEn, c.brand, c.reorderPoint), ('Edited', 'NewBrand', 9.0));
    });
  });
}
