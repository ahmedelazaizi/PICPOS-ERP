// UNPAIR-1: 2026-12-20, a phone unpaired locally but remained active on the host.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';

import '../helpers/lan_host_harness.dart';

void main() {
  test('paired phone revokes only itself without a user session', () async {
    final host = await LanHost.start(legacyToken: true);
    addTearDown(host.close);
    final fixture = await HostFixture.seed(host.db);
    final first = LanDevice(host.direct, 'phone-one');
    final second = LanDevice(host.direct, 'phone-two');
    final offer1 = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await first.pair(offer1.code, kind: 'pos')).status, 200);
    final offer2 = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await second.pair(offer2.code, kind: 'pos')).status, 200);

    final missing = await host.direct('POST', '/api/devices/self-revoke', {}, '{}');
    expect(missing.status, 401);
    final legacy = await host.direct('POST', '/api/devices/self-revoke', first.headers(bearer: 'legacy-shared-token'), '{}');
    expect(legacy.status, 401);
    final response = await first.post('/api/devices/self-revoke', {'deviceId': second.id}, withSession: false);
    expect(response.status, 200);
    expect((await host.pairing.deviceById(first.id))!.revoked, isTrue);
    expect((await host.pairing.deviceById(second.id))!.revoked, isFalse);
    final repeat = await first.post('/api/devices/self-revoke', {}, withSession: false);
    expect(repeat.status, 401);
    expect(repeat.json['error'], 'device_revoked');
    final otherRoute = await first.get('/api/branches', withSession: false);
    expect(otherRoute.status, 401);
    expect(otherRoute.json['error'], 'device_revoked');
  });

  test('production phone client interoperates with SQLite host', () async {
    final host = await LanHost.start();
    addTearDown(host.close);
    final fixture = await HostFixture.seed(host.db);
    final device = LanDevice(host.direct, 'cashier');
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect((await device.pair(offer.code, kind: 'pos')).status, 200);
    final base = await host.serve();
    final client = DeviceLanClient(
      kind: 'pos',
      transport: HttpApiTransport(kind: TransportKind.lan, baseUri: Uri.parse(base), policy: UrlPolicy.development),
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: ApiCredentials(deviceId: device.id, deviceToken: device.deviceToken),
    );
    await client.selfRevoke();
    expect((await host.pairing.deviceById(device.id))!.revoked, isTrue);
  });
}
