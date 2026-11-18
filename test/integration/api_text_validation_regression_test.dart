// DEFECT-090: reject overlong text before any mutation, without ORM details.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_errors.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late shelf.Handler router;
  setUp(() {
    db = AppDatabase.forTesting();
    router = ApiHandler(db).buildRouter().call;
  });
  tearDown(() => db.close());

  Future<shelf.Response> call(
    String method,
    String path,
    Map<String, dynamic> payload,
  ) async => await router(
    shelf.Request(
      method,
      Uri.parse('http://localhost/api/$path'),
      context: {ApiUserCtx.userIdKey: 1},
      body: jsonEncode(payload),
    ),
  );

  // Boundaries: absent/null (optional), exact limit, limit+1, Arabic UTF-16.
  for (final (resource, supplier) in [
    ('products', false),
    ('parties', false),
    ('parties', true),
  ]) {
    for (final method in ['POST', 'PUT']) {
      test(
        'DEFECT-090 $resource supplier=$supplier $method rejects 201-character Arabic name without writes',
        () async {
          final payload = <String, dynamic>{'name': 'س' * 201, 'code': 'LONG'};
          if (resource == 'parties') payload['isSupplier'] = supplier;
          final originalNames = resource == 'products'
              ? (await db.select(db.products).get()).map((p) => p.name).toList()
              : (await db.select(db.parties).get()).map((p) => p.name).toList();
          var path = resource;
          if (method == 'PUT') {
            final created = await call('POST', resource, {
              ...payload,
              'name': 'قبل',
            });
            expect(created.statusCode, 200);
            final id =
                (jsonDecode(await created.readAsString()) as Map)['serverId'];
            path = '$resource/$id';
          }
          final response = await call(method, path, payload);
          final body = await response.readAsString();
          expect(response.statusCode, 422, reason: body);
          final rejection = jsonDecode(body) as Map;
          expect(rejection['code'], 'text_too_long');
          expect(rejection['field'], 'name');
          expect(rejection['message'], isNotEmpty);
          expect(body, isNot(contains('Companion')));
          final names = resource == 'products'
              ? (await db.select(db.products).get()).map((p) => p.name)
              : (await db.select(db.parties).get()).map((p) => p.name);
          expect(names, [...originalNames, if (method == 'PUT') 'قبل']);
        },
      );
    }
  }

  test('DEFECT-090 exact 200-character product name is retained', () async {
    final response = await call('POST', 'products', {
      'code': 'BOUND',
      'name': 'س' * 200,
    });
    expect(response.statusCode, 200);
    expect((await db.select(db.products).get()).single.name, 'س' * 200);
  });

  for (final payload in <Map<String, dynamic>>[
    {'code': 'x' * 51},
    {'barcode': 'x' * 101},
    {'categoryName': 'x' * 101, 'categoryGlobalId': 'new-category'},
    {
      'units': [
        {'unitName': 'x' * 51},
      ],
    },
    {
      'barcodes': [
        {'barcode': 'x' * 51},
      ],
    },
  ]) {
    test(
      'DEFECT-090 invalid product text ${payload.keys.first} leaves no partial product',
      () async {
        final categoriesBefore = await db.select(db.categories).get();
        final response = await call('POST', 'products', {
          'name': 'صنف',
          'code': 'CHILD',
          ...payload,
        });
        expect(response.statusCode, 422);
        expect(await db.select(db.products).get(), isEmpty);
        expect(await db.select(db.categories).get(), categoriesBefore);
      },
    );
  }

  test(
    'DEFECT-090 all shared error helpers redact real ORM validation exceptions',
    () async {
      Object? validationFailure;
      try {
        await db
            .into(db.products)
            .insert(ProductsCompanion.insert(code: 'ORM', name: 'س' * 201));
      } catch (error) {
        validationFailure = error;
      }
      expect(validationFailure, isNotNull);
      final failure = validationFailure!;
      for (final response in [
        ApiErrors.fail(failure, 'create', statusCode: 422),
        ApiErrors.failClean(failure, code: 'invalid', statusCode: 422),
        ApiErrors.failJson(failure, null, 422),
      ]) {
        final body = await response.readAsString();
        expect((jsonDecode(body) as Map)['error'], 'internal_error');
        expect(body, isNot(contains('Companion')));
      }
    },
  );

  test(
    'DEFECT-090 nested batch errors are redacted but ordinary text remains intact',
    () async {
      for (final body in [
        {
          'results': [
            {'error': 'ServerException: secret database structure'},
          ],
        },
        {
          'products': [
            {'name': 'package: genuine product name'},
          ],
        },
      ]) {
        final guarded = const shelf.Pipeline()
            .addMiddleware(ApiErrors.middleware())
            .addHandler(
              (_) => shelf.Response.ok(
                jsonEncode(body),
                headers: {'content-type': 'application/json'},
              ),
            );
        final response = await guarded(
          shelf.Request('GET', Uri.parse('http://localhost/api/test')),
        );
        final returned = jsonDecode(await response.readAsString()) as Map;
        expect(response.statusCode, 200);
        if (body.containsKey('results')) {
          expect(returned['error'], 'internal_error');
        } else {
          expect(returned, body);
        }
      }
    },
  );

  for (final status in [200, 400, 500]) {
    test(
      'DEFECT-090 returned internal validation payload is redacted ($status)',
      () async {
        final guarded = const shelf.Pipeline()
            .addMiddleware(ApiErrors.middleware())
            .addHandler(
              (_) => shelf.Response(
                status,
                body: jsonEncode({
                  'success': false,
                  'details': {
                    'error': 'InvalidDataException: ProductsCompanion(secret)',
                  },
                }),
                headers: {'content-type': 'application/json'},
              ),
            );
        final response = await guarded(
          shelf.Request('GET', Uri.parse('http://localhost/api/test')),
        );
        final body = await response.readAsString();
        expect(response.statusCode, status);
        expect(body, isNot(contains('Companion')));
        expect((jsonDecode(body) as Map)['error'], 'internal_error');
      },
    );
  }
}
