import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeTransport transport;
  late WarehouseLanClient client;

  ApiResponse reply(ApiRequest r) {
    if (r.path == WhDocPaths.purchaseSuppliers) {
      return const ApiResponse(200, '{"suppliers":[{"id":3,"name":"Alpha","phone":"05"}]}');
    }
    if (r.path == WhDocPaths.purchaseItems) {
      return const ApiResponse(
          200, '{"items":[{"id":5,"code":"R","name":"Rice","barcode":"6","trackExpiry":true,"taxRate":15,"lastCost":"33"}],"costVisible":true}');
    }
    if (r.path == WhDocPaths.purchaseOptions) {
      return const ApiResponse(200, '{"warehouses":[{"id":1,"name":"Main"}],"safes":[{"id":2,"name":"Till"}]}');
    }
    if (r.path == WhDocPaths.purchaseInvoices) {
      return const ApiResponse(200, '{"invoiceId":9,"invoiceNumber":"PUR-0009","status":"pending"}');
    }
    return const ApiResponse(200, '{}');
  }

  setUp(() {
    transport = FakeTransport(TransportKind.lan, handler: reply);
    client = WarehouseLanClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 't'),
      credentials: const ApiCredentials(deviceId: 'd1', deviceToken: 'TKN', sessionToken: 'SESS'),
    );
  });

  test('suppliers: query travels, DTO parses', () async {
    final s = (await client.purchaseSuppliers('alp')).single;
    expect(transport.requests.last.query['q'], 'alp');
    expect((s.id, s.name, s.phone), (3, 'Alpha', '05'));
  });

  test('items: barcode or name, trackExpiry/taxRate/lastCost parse', () async {
    final i = (await client.purchaseItems(barcode: '6')).single;
    expect(transport.requests.last.query['barcode'], '6');
    expect(i.trackExpiry, isTrue);
    expect(i.taxRate, 15);
    expect(i.lastCost, '33');
  });

  test('options parse warehouses and safes', () async {
    final o = await client.purchaseOptions();
    expect(o.warehouses.single.name, 'Main');
    expect(o.safes.single.id, 2);
  });

  test('createPurchaseInvoice is a write: carries the idempotency key and the body; answer has the number', () async {
    final body = {
      'globalId': 'doc-00000001',
      'supplierId': 3,
      'warehouseId': 1,
      'lines': [const WhPurchaseLineInput(lineGlobalId: 'l1', productId: 5, quantity: '2', unitCost: '4', batchNumber: 'B').toJson()],
    };
    final r = await client.createPurchaseInvoice(body, commandId: 'cmd-pi-0001');
    final req = transport.requests.last;
    expect(req.method, 'POST');
    expect(req.path, '/api/m1/wh/purchase-invoices');
    expect(req.headers['x-idempotency-key'], 'cmd-pi-0001');
    expect(jsonEncode(req.body), contains('"batchNumber":"B"'));
    expect(r.invoiceNumber, 'PUR-0009');
  });

  test('line input omits empty optionals', () {
    expect(const WhPurchaseLineInput(lineGlobalId: 'l', productId: 1, quantity: '1', unitCost: '2', discount: '').toJson().keys,
        ['lineGlobalId', 'productId', 'quantity', 'unitCost']);
  });
}
