import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeTransport transport;
  late M1PosApiClient api;
  ApiResponse Function(ApiRequest) answer = (_) => const ApiResponse(404, '{}');
  final sent = <ApiRequest>[];

  setUp(() {
    sent.clear();
    transport = FakeTransport(
      TransportKind.lan,
      handler: (request) {
        sent.add(request);
        return answer(request);
      },
    );
    api = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'd',
        deviceToken: 't',
        sessionToken: 's',
      ),
    );
  });

  test('listPrinters parses printers, the bound terminal and the default', () async {
    answer = (_) => const ApiResponse(
      200,
      '{"terminal":{"id":4,"name":"Counter A"},"defaultPrinterId":2,'
      '"defaultSource":"terminal","printers":['
      '{"id":2,"name":"Counter A thermal","role":"receipt","connectionType":"usb",'
      '"paperWidthMm":80,"terminalId":4,"terminalName":"Counter A","isTerminalDefault":true},'
      '{"id":3,"name":"Laser","role":"a4","connectionType":"network",'
      '"paperWidthMm":210,"terminalId":null,"terminalName":null,"isTerminalDefault":false}]}',
    );
    final result = await api.listPrinters();
    expect(sent.single.method, 'GET');
    expect(sent.single.path, M1Routes.printers);
    expect(result.terminalId, 4);
    expect(result.terminalName, 'Counter A');
    expect(result.defaultSource, 'terminal');
    expect(result.defaultPrinter?.name, 'Counter A thermal');
    expect(result.printers.map((p) => p.role), ['receipt', 'a4']);
    expect(result.printers.first.isTerminalDefault, isTrue);
    expect(result.printers.last.paperWidthMm, 210);
    expect(result.printers.last.terminalId, isNull);
  });

  test('listPrinters without a terminal has no default printer object', () async {
    answer = (_) => const ApiResponse(
      200,
      '{"terminal":null,"defaultPrinterId":null,"defaultSource":null,"printers":[]}',
    );
    final result = await api.listPrinters();
    expect(result.terminalId, isNull);
    expect(result.defaultPrinter, isNull);
    expect(result.printers, isEmpty);
  });

  test('printReceipt posts the document, optional printer and a request id', () async {
    answer = (_) => const ApiResponse(
      200,
      '{"status":"accepted","duplicate":false,"invoiceNumber":"INV-7",'
      '"printer":{"id":2,"name":"Counter A thermal"},"printerSource":"terminal"}',
    );
    final result = await api.printReceipt(invoiceNumber: 'INV-7');
    final body = sent.single.body as Map;
    expect(sent.single.method, 'POST');
    expect(sent.single.path, M1Routes.printReceipt);
    expect(body['documentType'], 'sales_receipt');
    expect(body['invoiceNumber'], 'INV-7');
    expect(body.containsKey('printerId'), isFalse);
    expect(body['requestId'], isA<String>());
    expect(result.printerName, 'Counter A thermal');
    expect(result.duplicate, isFalse);

    await api.printReceipt(
      invoiceNumber: 'INV-7',
      printerId: 9,
      requestId: 'fixed-1',
    );
    final second = sent.last.body as Map;
    expect(second['printerId'], 9);
    expect(second['requestId'], 'fixed-1');
  });

  test('printReceipt surfaces the server code and plain message', () async {
    answer = (_) => const ApiResponse(
      503,
      '{"status":"failed","error":"print_unavailable","message":"الطباعة من الحاسوب غير متاحة"}',
    );
    await expectLater(
      api.printReceipt(invoiceNumber: 'INV-7'),
      throwsA(
        isA<M1PosApiError>()
            .having((e) => e.code, 'code', 'print_unavailable')
            .having((e) => e.error.message, 'message', contains('غير متاحة'))
            .having((e) => e.retryable, 'retryable', isTrue),
      ),
    );
  });

  test('pairing result exposes the bound terminal when the desktop sends it', () async {
    answer = (_) => const ApiResponse(
      200,
      '{"token":"T","deviceId":"x","branchId":3,"branchCode":"B3",'
      '"terminalCode":"T01","terminalId":4,"terminalName":"Counter A"}',
    );
    final client = DeviceLanClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      kind: 'pos',
    );
    final result = await client.pair(
      code: 'ABCD2345',
      deviceId: 'x',
      deviceName: 'phone',
    );
    expect(result.terminalId, 4);
    expect(result.terminalName, 'Counter A');
    expect(result.terminalCode, 'T01');

    answer = (_) => const ApiResponse(
      200,
      '{"token":"T","deviceId":"x","branchId":3,"branchCode":"B3","terminalCode":"T02"}',
    );
    final auto = await client.pair(
      code: 'ABCD2345',
      deviceId: 'x',
      deviceName: 'phone',
    );
    expect(auto.terminalId, isNull);
    expect(auto.terminalName, isNull);
  });
}
