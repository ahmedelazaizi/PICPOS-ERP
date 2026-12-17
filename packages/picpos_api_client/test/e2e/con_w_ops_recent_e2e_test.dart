// E2E (CON-W): the real `CloudManageClient` against the real cloud server.
// The (simulated) office pushes signed `ops.recent` snapshots; the phone reads
// them, `verifySnapshot` passes on each and the rows parse.
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

import 'support/e2e_cloud.dart';
import 'support/e2e_desktop.dart';

void main() {
  late E2eCloud cloud;
  late E2eDesktop desk;

  CloudManageClient newClient() => CloudManageClient(
    transport: HttpApiTransport(
      kind: TransportKind.cloud,
      baseUri: Uri.parse(cloud.url),
      policy: UrlPolicy.development,
    ),
    headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
  );

  Future<CloudManageClient> signedIn(String gid, String username) async {
    final c = newClient();
    await c.pair(
      code: await desk.adminPairingCode(gid),
      deviceId: newCommandId(),
      deviceName: 'E2E',
      appVersion: '0.1.0+1',
    );
    await c.login(username: username, password: E2eDesktop.defaultPassword);
    return c;
  }

  Map<String, Object?> row(String key, String type, int at, {int branch = 1, String? amount = '12.750'}) => {
    'key': key,
    'type': type,
    'at': at,
    'branchId': branch,
    'user': 'Ahmed',
    'ref': 'DOC-1',
    'amount': amount,
    'status': 'completed',
    'note': null,
  };

  setUpAll(() async {
    cloud = await E2eCloud.start(pairLimit: 100);
    desk = await E2eDesktop.link(cloud);
    const base = ['mobile_admin_access', 'dashboard_sales_today'];
    final r = await desk.pushUsers([
      await desk.userJson('cw-owner', 'cwowner', permissions: base),
      await desk.userJson('cw-b2', 'cwb2', permissions: base, branchScope: [2]),
      await desk.userJson('cw-nosales', 'cwnosales', permissions: ['mobile_admin_access', 'dashboard_profit']),
    ]);
    expect(r.status, 200, reason: '$r');
    final now = DateTime.now().toUtc();
    final ms = now.millisecondsSinceEpoch;
    final pushed = await desk.pushSnapshots([
      await desk.signed(
        SnapshotKinds.opsRecent,
        {
          'limit': 50,
          'rows': [
            row('sale:3', 'sale', ms),
            {...row('shift_force_close:8', 'shift_force_close', ms - 1000, amount: null), 'note': 'power cut'},
            {'type': 'sale', 'at': ms - 2000}, // incomplete row from a newer desktop
            row('gift_card:1', 'gift_card', ms - 3000), // type unknown to this phone
          ],
        },
        asOf: now,
      ),
      await desk.signed(
        SnapshotKinds.opsRecent,
        {
          'limit': 50,
          'rows': [row('sale:1', 'sale', ms - 4000, branch: 1)],
        },
        scope: 'branch:1',
        asOf: now,
      ),
      await desk.signed(
        SnapshotKinds.opsRecent,
        {
          'limit': 50,
          'rows': [row('sale_return:4', 'sale_return', ms - 5000, branch: 2)],
        },
        scope: 'branch:2',
        asOf: now,
      ),
    ]);
    expect(pushed.status, 200, reason: '$pushed');
  });
  tearDownAll(() => cloud.stop());

  test('the owner reads all and branch:1, every signature verifies and rows parse', () async {
    final c = await signedIn('cw-owner', 'cwowner');
    final verifier = PayloadVerifier.fromBase64(desk.publicKey);
    final res = await c.verifiedSnapshots(verifier, kinds: [SnapshotKinds.opsRecent]);
    final all = res.find(SnapshotKinds.opsRecent, 'all')!;
    expect(await verifySnapshot(all, verifier), isTrue);
    final p = OpsRecentPayload.parse(all.payload);
    expect([for (final r in p.rows) r.key], ['sale:3', 'shift_force_close:8', 'gift_card:1']);
    expect(p.skipped, 1);
    expect(p.rows[1].note, 'power cut');
    expect(p.rows.last.isKnownType, isFalse);
    expect(p.rows.first.amount, '12.750');

    final b1 = res.find(SnapshotKinds.opsRecent, 'branch:1')!;
    expect(await verifySnapshot(b1, verifier), isTrue);
    expect(OpsRecentPayload.parse(b1.payload).rows.single.key, 'sale:1');
  });

  test('a user restricted to branch 2 gets only branch:2', () async {
    final c = await signedIn('cw-b2', 'cwb2');
    final verifier = PayloadVerifier.fromBase64(desk.publicKey);
    final res = await c.verifiedSnapshots(verifier, kinds: [SnapshotKinds.opsRecent]);
    expect(res.find(SnapshotKinds.opsRecent, 'all'), isNull);
    expect(res.find(SnapshotKinds.opsRecent, 'branch:1'), isNull);
    final b2 = res.find(SnapshotKinds.opsRecent, 'branch:2')!;
    expect(await verifySnapshot(b2, verifier), isTrue);
    expect(OpsRecentPayload.parse(b2.payload).rows.single.type, 'sale_return');
  });

  test('a user without dashboard_sales_today gets nothing', () async {
    final c = await signedIn('cw-nosales', 'cwnosales');
    final verifier = PayloadVerifier.fromBase64(desk.publicKey);
    final res = await c.verifiedSnapshots(verifier, kinds: [SnapshotKinds.opsRecent]);
    expect(res.items, isEmpty);
  });
}
