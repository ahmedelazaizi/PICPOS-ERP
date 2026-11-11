import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  WarehouseLanClient clientFor(String body) => WarehouseLanClient(
        transport: FakeTransport(TransportKind.lan, handler: (_) => ApiResponse(200, body)),
        headers: const ApiHeaderBuilder(appVersion: 't'),
        credentials: const ApiCredentials(deviceId: 'd1', deviceToken: 'TKN', sessionToken: 'SESS'),
      );

  test('purchaseOrderList keeps the diagnostics counts', () async {
    final l = await clientFor('{"orders":[],"diagnostics":{"hiddenDraft":2,"hiddenOtherWarehouse":1,'
            '"hiddenOtherBranch":3,"scopeBranchId":7,"scopeBranchName":"Amman","scopeWarehouseCount":2}}')
        .purchaseOrderList();
    expect(l.orders, isEmpty);
    expect(l.diagnostics.hiddenDraft, 2);
    expect(l.diagnostics.hiddenOtherWarehouse, 1);
    expect(l.diagnostics.hiddenOtherBranch, 3);
    expect(l.diagnostics.scopeBranchId, 7);
    expect(l.diagnostics.scopeBranchName, 'Amman');
    expect(l.diagnostics.scopeWarehouseCount, 2);
  });

  test('an older office without diagnostics yields zero counts', () async {
    final l = await clientFor('{"orders":[]}').purchaseOrderList();
    expect(l.diagnostics.hiddenDraft, 0);
    expect(l.diagnostics.scopeBranchName, isNull);
  });
}
