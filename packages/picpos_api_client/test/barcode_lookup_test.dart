import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

const _credentials = ApiCredentials(
  deviceId: 'd',
  deviceToken: 't',
  sessionToken: 's',
);

/// Serves [total] products (id 1..total) exactly like the desktop route:
/// `pageSize` rows per page, stable order, honest `hasMore`.
M1PosApiClient _pagedClient(int total, {List<int>? requestedPages}) {
  final transport = FakeTransport(
    TransportKind.lan,
    handler: (r) {
      final page = int.parse(r.query['page']!);
      final size = int.parse(r.query['pageSize']!);
      requestedPages?.add(page);
      final from = page * size;
      final ids = [for (var i = from + 1; i <= total && i <= from + size; i++) i];
      return ApiResponse(
        200,
        jsonEncode({
          'branch': {'id': 1},
          'warehouse': {'id': 1},
          'user': {'id': 1},
          'catalog': [
            for (final id in ids)
              {
                'id': id,
                'barcode': '${100000 + id}',
                'barcodes': ['ALT-$id'],
                'productUnits': [
                  {'barcode': 'BOX-$id'},
                ],
              },
          ],
          'page': page,
          'pageSize': size,
          'hasMore': from + size < total,
        }),
      );
    },
  );
  return M1PosApiClient(
    transport: transport,
    headers: const ApiHeaderBuilder(appVersion: 'test'),
    credentials: _credentials,
  );
}

void main() {
  group('normalizeScannedBarcode', () {
    test('strips scanner suffix, spaces and invisible marks', () {
      expect(normalizeScannedBarcode(' 62 81\u200E00\r\n'), '628100');
      expect(normalizeScannedBarcode('6281\t\n'), '6281');
    });

    test('converts Arabic-Indic and Persian digits, keeps leading zeros', () {
      expect(normalizeScannedBarcode('٠٠١٢٣٤٥٦٧٨٩'), '0012345678' '9');
      expect(normalizeScannedBarcode('۰۰۷'), '007');
    });

    test('keeps case and letters untouched', () {
      expect(normalizeScannedBarcode('Ab-12'), 'Ab-12');
    });
  });

  group('bootstrapAll', () {
    test('returns every product of a 1500-product catalog, not one page',
        () async {
      final pages = <int>[];
      final result = await _pagedClient(1500, requestedPages: pages).bootstrapAll();

      expect(result.catalog.items, hasLength(1500));
      expect(result.catalog.hasMore, isFalse);
      expect(pages, [0, 1, 2, 3, 4, 5]); // 250 per page
      expect(result.catalog.findByBarcode('101500')?['id'], 1500);
    });

    test('the single-page bootstrap alone misses a product past page one',
        () async {
      final first = await _pagedClient(1500).bootstrap();

      expect(first.catalog.items, hasLength(100));
      expect(first.catalog.hasMore, isTrue);
      expect(first.catalog.findByBarcode('101500'), isNull);
    });

    test('stops when the server repeats a page while claiming hasMore',
        () async {
      var calls = 0;
      final api = M1PosApiClient(
        transport: FakeTransport(
          TransportKind.lan,
          handler: (r) {
            calls++;
            return const ApiResponse(
              200,
              '{"catalog":[{"id":1}],"page":0,"pageSize":1,"hasMore":true}',
            );
          },
        ),
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: _credentials,
      );

      final result = await api.bootstrapAll(pageSize: 1);

      expect(result.catalog.items, hasLength(1));
      expect(calls, 2);
    });
  });

  group('M1PosCatalogPage.findByBarcode', () {
    final catalog = M1PosCatalogPage(
      items: [
        {'id': 1, 'barcode': '0001234', 'barcodes': <String>[], 'name': '1234'},
        {
          'id': 2,
          'barcode': ' 5550 ',
          'barcodes': ['ALT-2'],
          'productUnits': [
            {'barcode': 'BOX-2'},
          ],
        },
      ],
      page: 0,
      pageSize: 2,
      hasMore: false,
    );

    test('matches leading zeros exactly, never the zero-stripped value', () {
      expect(catalog.findByBarcode('0001234')?['id'], 1);
      expect(catalog.findByBarcode('1234'), isNull);
    });

    test('matches alternate, unit and space-padded stored barcodes', () {
      expect(catalog.findByBarcode('ALT-2\r\n')?['id'], 2);
      expect(catalog.findByBarcode('BOX-2')?['id'], 2);
      expect(catalog.findByBarcode('٥٥٥٠')?['id'], 2);
    });

    test('returns null for blank or unknown input', () {
      expect(catalog.findByBarcode('  \r\n'), isNull);
      expect(catalog.findByBarcode('nope'), isNull);
    });
  });
}
