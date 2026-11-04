import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeTransport transport;
  late M1PosApiClient api;
  final credentials = const ApiCredentials(
    deviceId: 'd',
    deviceToken: 't',
    sessionToken: 's',
  );

  setUp(() {
    transport = FakeTransport(
      TransportKind.lan,
      handler: (r) {
        if (r.path == M1Routes.posBootstrap)
          return const ApiResponse(
            200,
            '{"branch":{"id":2},"warehouse":{"id":4},"user":{"id":8},"paymentMethods":["cash"],"safes":[],"policy":{},"catalog":[{"id":1}],"page":0,"pageSize":100,"hasMore":false}',
          );
        if (r.path == M1Routes.sales && (r.body as Map)['dryRun'] == true)
          return const ApiResponse(200, '{"total":12}');
        if (r.path == M1Routes.sales)
          return const ApiResponse(
            200,
            '{"invoiceNumber":"B-POS-1","idempotencyKey":"key-1","duplicate":true}',
          );
        if (r.path == M1Routes.invoiceLookup)
          return const ApiResponse(200, '{"invoiceNumber":"B-POS-1"}');
        return const ApiResponse(404, '{"error":"not_found"}');
      },
    );
    api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: credentials,
    );
  });

  test('bootstrap decodes typed page and authenticated scope', () async {
    final result = await api.bootstrap();
    expect(result.branch['id'], 2);
    expect(result.catalog.items, hasLength(1));
    expect(transport.requests.single.headers['x-session-token'], 's');
  });

  test('preview marks request dryRun and exposes server total', () async {
    final result = await api.preview({'items': []});
    expect(result.fields['total'], 12);
    expect((transport.requests.single.body as Map)['dryRun'], isTrue);
  });

  test(
    'create uses caller-stable idempotency key and identifies duplicate',
    () async {
      final result = await api.createSale({
        'globalId': 'g',
      }, idempotencyKey: 'key-1');
      expect(result.duplicate, isTrue);
      expect(transport.requests.single.headers['x-idempotency-key'], 'key-1');
    },
  );

  test('lookup encodes invoice identity', () async {
    expect((await api.lookup(globalId: 'gid'))['invoiceNumber'], 'B-POS-1');
    expect(transport.requests.single.query['globalId'], 'gid');
  });

  test('maps financial HTTP failures into known typed API errors', () async {
    for (final entry in <int, ApiErrorKind>{
      403: ApiErrorKind.forbidden,
      409: ApiErrorKind.conflict,
      422: ApiErrorKind.rejected,
      429: ApiErrorKind.rateLimited,
    }.entries) {
      transport.handler = (_) =>
          ApiResponse(entry.key, '{"error":"known_error"}');
      await expectLater(
        api.bootstrap(),
        throwsA(
          isA<M1PosApiError>().having((e) => e.kind, 'kind', entry.value),
        ),
      );
    }
  });

  test('idempotency key generation yields UUID-shaped token', () {
    expect(api.newIdempotencyKey(), matches(RegExp(r'^[0-9a-f-]{36}$')));
  });
}
