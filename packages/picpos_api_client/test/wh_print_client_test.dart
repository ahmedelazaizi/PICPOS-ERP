import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  test(
    'warehouse printer discovery and label request carry paired credentials',
    () async {
      final requests = <ApiRequest>[];
      final api = WarehouseLanClient(
        transport: FakeTransport(
          TransportKind.lan,
          handler: (r) {
            requests.add(r);
            return r.method == 'GET'
                ? const ApiResponse(
                    200,
                    '{"defaultPrinterId":7,"defaultSource":"branch",'
                    '"printers":[{"id":7,"name":"Labels","role":"label","connectionType":"usb"}]}',
                  )
                : const ApiResponse(
                    200,
                    '{"status":"accepted","duplicate":true,"printer":{"id":7,"name":"Labels"}}',
                  );
          },
        ),
        headers: const ApiHeaderBuilder(appVersion: 'test'),
        credentials: const ApiCredentials(
          deviceId: 'wh',
          deviceToken: 'dt',
          sessionToken: 'st',
        ),
      );
      expect((await api.listPrinters()).defaultPrinter?.name, 'Labels');
      final printed = await api.printLabel(
        kind: 'item',
        ref: '001',
        requestId: 'retry-1',
        printerId: 7,
        copies: 3,
      );
      expect(printed.duplicate, isTrue);
      expect(requests.last.path, '/api/m1/print/label');
      expect(requests.last.body, {
        'kind': 'item',
        'ref': '001',
        'requestId': 'retry-1',
        'printerId': 7,
        'copies': 3,
      });
      expect(requests.last.headers['x-session-token'], 'st');
      expect(requests.last.headers['authorization'], 'Bearer dt');
    },
  );

  test('warehouse preserves the desktop printer error', () async {
    final api = WarehouseLanClient(
      transport: FakeTransport(
        TransportKind.lan,
        handler: (_) => const ApiResponse(
          503,
          '{"error":"print_unavailable","message":"Open desktop"}',
        ),
      ),
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'wh',
        deviceToken: 'dt',
        sessionToken: 'st',
      ),
    );
    await expectLater(
      api.printLabel(kind: 'location', ref: 'BIN', requestId: 'retry-2'),
      throwsA(
        isA<ApiError>().having((e) => e.code, 'code', 'print_unavailable'),
      ),
    );
  });
}
