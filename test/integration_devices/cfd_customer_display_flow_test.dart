// Integration review 2026-11-04: the customer-facing display (CFD) chain.
//
//   cart (CartState) -> CfdService.broadcastCart -> CfdNetworkTransport (SSE
//   events) -> GET /api/cfd/stream -> the page served at GET /cfd.
//
// The first two tests pin the in-process half (what the display receives).
// The HTTP half is exercised against the REAL LAN pipeline; the two skipped
// tests are the defects found by this review (run with --run-skipped).
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;

import 'package:picpos_erp/domain/entities/cart_item_entity.dart';
import 'package:picpos_erp/presentation/pos/providers/cart_controller.dart';
import 'package:picpos_erp/services/cfd/cfd_transport.dart';
import 'package:picpos_erp/services/cfd_service.dart';

import '../helpers/lan_host_harness.dart';

Map<String, dynamic> _decodeEvent(String event) {
  expect(event, startsWith('data: '));
  expect(event, endsWith('\n\n'));
  return jsonDecode(event.substring(6).trim()) as Map<String, dynamic>;
}

void main() {
  final cfd = CfdService.instance;

  const cart = CartState(
    items: [
      CartItemEntity(
        productId: 1,
        productName: 'قهوة',
        productCode: 'C1',
        quantity: 2,
        unitPrice: 15,
      ),
    ],
    selectedCustomerName: 'أحمد',
  );

  test('every connected display receives the cart as one SSE event, then the '
      'idle screen when the cart empties', () async {
    final screenA = StreamIterator(cfd.connect());
    final screenB = StreamIterator(cfd.connect());
    addTearDown(() async {
      await screenA.cancel();
      await screenB.cancel();
    });

    cfd.broadcastCart(cart);
    for (final screen in [screenA, screenB]) {
      expect(await screen.moveNext(), isTrue);
      final json = _decodeEvent(screen.current);
      final items = (json['items'] as List).cast<Map<String, dynamic>>();
      expect(items.single['name'], 'قهوة');
      expect(items.single['qty'], 2);
      expect(json['total'], 30);
      expect(json['customer'], 'أحمد');
    }

    cfd.broadcastIdle();
    expect(await screenA.moveNext(), isTrue);
    final idle = _decodeEvent(screenA.current);
    expect(idle['type'], 'idle');
    expect(idle['welcomeMessage'], cfd.displayConfig.welcomeMessage);
  });

  test('fields hidden in the display settings never leave the till', () async {
    final transport = cfd.networkTransport;
    final screen = StreamIterator(transport.connectClient());
    addTearDown(screen.cancel);

    transport.sendCartUpdate(
      const CfdCartData(
        items: [CfdCartItem(name: 'شاي', quantity: 1, price: 5, total: 5)],
        subtotal: 5,
        discountPercent: 0,
        taxAmount: 0.8,
        total: 5.8,
        customerName: 'سري',
      ),
      const CfdDisplayConfig(
        showItemPrice: false,
        showTax: false,
        showCustomerName: false,
      ),
    );
    expect(await screen.moveNext(), isTrue);
    final json = _decodeEvent(screen.current);
    expect((json['items'] as List).single, {
      'name': 'شاي',
      'qty': 1,
      'total': 5,
    });
    expect(json.containsKey('tax'), isFalse);
    expect(json.containsKey('customer'), isFalse);
    expect(json['total'], 5.8);
  });

  group('over the LAN server', () {
    late LanHost host;

    setUp(() async {
      host = await LanHost.start();
    });
    tearDown(() => host.close());

    test(
      'GET /cfd serves the display page without any credential, and the page '
      'subscribes to /api/cfd/stream',
      () async {
        final r = await host.direct('GET', '/cfd', const {}, null);
        expect(r.status, 200);
        expect(r.body, contains("new EventSource('/api/cfd/stream')"));
      },
    );

    test(
      'the display page can open its event stream without a device bearer '
      '(a browser EventSource cannot send one)',
      () async {
        final r = await host.direct('GET', '/api/cfd/stream', const {}, null);
        expect(r.status, 200);
      },
      skip:
          'DEFECT INT-01 (2026-11-04 review): /api/cfd/stream (and /api/menu) '
          'are not in ApiAuthMiddleware._exemptPrefixes (api_auth_middleware.dart:52-60; '
          "'/cfd' matches only '/cfd' and '/cfd/...'), so the page gets 401. "
          'Run with --run-skipped.',
    );

    test(
      'a client that holds the stream receives the cart event as bytes',
      () async {
        final offer = await host.issue(kind: 'client', branchId: 1);
        final dev = LanDevice(host.direct, 'cfd-tablet');
        expect((await dev.pair(offer.code)).status, 200);
        final res = await host.handler(
          shelf.Request(
            'GET',
            Uri.parse('http://lan.test/api/cfd/stream'),
            headers: dev.headers(),
          ),
        );
        expect(res.statusCode, 200);
        final first = res.read().first;
        cfd.broadcastCart(cart);
        final bytes = await first.timeout(const Duration(seconds: 5));
        expect(utf8.decode(bytes), startsWith('data: '));
      },
      skip:
          'DEFECT INT-02 (2026-11-04 review): ApiDisplayHandler.cfdStream '
          'returns Response.ok(Stream<String>) (api_display_handler.dart:66-76); '
          'shelf 1.4.2 Body casts a non-byte Stream to Stream<List<int>> '
          '(body.dart:65-66) so the first event fails with a type error. '
          'Run with --run-skipped.',
    );
  });
}
