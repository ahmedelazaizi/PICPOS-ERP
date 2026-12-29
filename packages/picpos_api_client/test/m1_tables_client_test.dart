import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeTransport transport;
  late M1TablesClient api;

  setUp(() {
    transport = FakeTransport(TransportKind.lan);
    api = M1TablesClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'd',
        deviceToken: 't',
        sessionToken: 's',
      ),
    );
  });

  String? keyOf(ApiRequest r) => r.headers['x-idempotency-key'];

  test('every write carries its own key and a retry reuses it', () async {
    transport.handler = (_) => const ApiResponse(200, '{}');
    final commands = [
      M1TableCommands.open('t1', guestCount: 2),
      M1TableCommands.open('t1', guestCount: 2, onPaidTable: true),
      M1TableCommands.discardEmptyOrder('o1'),
      M1TableCommands.itemNotes('o1', 'i1', 'no onion'),
      M1TableCommands.requestBill('o1'),
    ];
    for (final command in commands) {
      transport.requests.clear();
      transport.failWith = ApiError.network('cut');
      await expectLater(
        api.send(command),
        throwsA(
          isA<M1PosApiError>().having((e) => e.retryable, 'retryable', isTrue),
        ),
      );
      expect(transport.requests, hasLength(1), reason: 'nothing is queued');
      transport.failWith = null;
      await api.send(command);
      expect(transport.requests.map(keyOf).toSet(), {command.idempotencyKey});
      expect(transport.requests, hasLength(2));
    }
    expect(
      {for (final c in commands) c.idempotencyKey},
      hasLength(commands.length),
    );
    expect(
      [for (final c in commands) c.path],
      [
        '/api/m1/tables/t1/open',
        '/api/m1/tables/t1/open-on-paid',
        '/api/m1/tables/orders/o1/discard',
        '/api/m1/tables/orders/o1/items/i1/notes',
        '/api/m1/tables/orders/o1/bill-request',
      ],
    );
  });

  test('the cart sends the wanted order and its base, with no price', () async {
    transport.handler = (_) => const ApiResponse(
      200,
      '{"order":{"gid":"o1","tableGid":"t1","status":"open","total":20,'
      '"items":[{"gid":"i1","productId":7,"productName":"Tea","quantity":2,'
      '"unitPrice":10}],"kitchenSent":[{"productId":7,"quantity":2}]},'
      '"tickets":[{"workOrderGid":"w1","orderNumber":"WO-1","station":"bar",'
      '"printed":false,"printError":"offline printer"}]}',
    );
    final result = await api.send(
      M1TableCommands.cart(
        'o1',
        base: {7: 1},
        lines: const [
          M1TableCartLine(productId: 7, productName: 'Tea', quantity: 2),
        ],
      ),
    );
    final sent = transport.requests.single;
    expect(sent.path, '/api/m1/tables/orders/o1/cart');
    expect(sent.body, {
      'base': [
        {'productId': 7, 'quantity': 1.0},
      ],
      'lines': [
        {'productId': 7, 'productName': 'Tea', 'quantity': 2.0, 'unitPrice': 0},
      ],
      'sendToKitchen': true,
    });
    expect(result.order.quantities, {7: 2.0});
    expect(result.order.kitchenSent, {7: 2.0});
    expect(result.allPrinted, isFalse);
    expect(result.tickets.single.printError, 'offline printer');
  });

  test('a line already ordered goes back with its price, unit and additions; '
      'a new piece carries none', () async {
    transport.handler = (_) => const ApiResponse(
      200,
      '{"order":{"gid":"o1","tableGid":"t1","status":"open","total":5,'
      '"items":[]},"tickets":[]}',
    );
    final carton = M1TableItem.fromJson({
      'gid': 'i1',
      'productId': 7,
      'productName': 'Cola',
      'quantity': 1,
      'unitPrice': 5,
      'total': 5,
      'unitName': 'carton',
      'quantityInBase': 12,
      'config': '{"v":1,"b":5.0}',
    });
    expect(carton.title, 'Cola (carton)');
    await api.send(
      M1TableCommands.cart(
        'o1',
        base: {7: 1},
        baseLines: [M1TableCartLine.of(carton)],
        lines: [
          M1TableCartLine.of(carton),
          const M1TableCartLine(productId: 7, productName: 'Cola', quantity: 1),
        ],
      ),
    );
    final body = transport.requests.single.body! as Map;
    const ordered = {
      'productId': 7,
      'productName': 'Cola',
      'quantity': 1.0,
      'unitPrice': 5.0,
      'unitName': 'carton',
      'quantityInBase': 12.0,
      'config': '{"v":1,"b":5.0}',
    };
    expect(body['baseLines'], [ordered]);
    expect(body['lines'], [
      ordered,
      {'productId': 7, 'productName': 'Cola', 'quantity': 1.0, 'unitPrice': 0},
    ]);
  });

  test('reprint and live use the phone routes', () async {
    transport.handler = (request) => request.method == 'GET'
        ? const ApiResponse(
            200,
            '{"serverTime":"2026-11-08T14:00:00","sections":[],'
            '"tables":[{"gid":"t1","name":"T1","capacity":4,'
            '"status":"available"}],"orders":[]}',
          )
        : const ApiResponse(
            200,
            '{"workOrderGid":"w1","orderNumber":"WO-1","station":"bar",'
            '"printed":true}',
          );
    final snapshot = await api.live();
    expect(snapshot.tables.single.name, 'T1');
    final ticket = await api.send(M1TableCommands.reprint('w1'));
    expect(ticket.printed, isTrue);
    expect(
      [for (final r in transport.requests) r.path],
      ['/api/m1/tables/live', '/api/m1/tables/work-orders/w1/reprint'],
    );
  });

  test('a desktop without the feature does not support tables', () async {
    transport.handler = (_) =>
        const ApiResponse(200, '{"hostFeatures":["voucher_discount_bank"]}');
    expect(await api.hostSupportsTables(), isFalse);
    transport.handler = (_) => const ApiResponse(200, '{"status":"ok"}');
    expect(await api.hostSupportsTables(), isFalse);
    transport.handler = (_) =>
        const ApiResponse(200, '{"hostFeatures":["tables_host_v1"]}');
    expect(await api.hostSupportsTables(), isTrue);
    // Unreachable is not "unsupported": the screen must say offline.
    transport.failWith = ApiError.network('cut');
    await expectLater(api.hostSupportsTables(), throwsA(isA<M1PosApiError>()));
  });

  test('a rejection keeps the wire code', () async {
    transport.handler = (_) => const ApiResponse(
      409,
      '{"error":"table_order_changed","code":"table_order_changed",'
      '"message":"changed"}',
    );
    await expectLater(
      api.send(M1TableCommands.requestBill('o1')),
      throwsA(
        isA<M1PosApiError>()
            .having((e) => e.code, 'code', 'table_order_changed')
            .having((e) => e.retryable, 'retryable', isFalse),
      ),
    );
  });
}
