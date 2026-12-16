// E2E (CON-Q): عميل `CloudManageClient` الحقيقي ↔ خادم السحابة الحقيقي.
// أمر حقيقي يمر queued ثم done ثم يظهر في commandHistory بحالته، ويومان من
// اللقطات اليومية يظهران في snapshotHistory وكلٌّ منهما يمر verifySnapshot.
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:test/test.dart';

import 'support/e2e_cloud.dart';
import 'support/e2e_desktop.dart';

void main() {
  late E2eCloud cloud;
  late E2eDesktop desk;
  const owner = 'cq-owner', other = 'cq-other';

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

  Future<RemoteResult> send(
    CloudManageClient c,
    PayloadSigner deviceKey,
    String gid,
    int draftId,
  ) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return signCommandEnvelope(
      CommandEnvelope.build(
        aud: 'A1B2C3D4E5F60718293A4B5C6D7E8F90',
        deviceId: c.credentials.deviceId!,
        userId: gid,
        id: newCommandId(),
        type: 'approve.sales_return_draft',
        params: {'draftId': draftId, 'branchId': 2},
        iat: now,
        pinAt: now - 1000,
      ),
      deviceKey,
    ).then(c.submitSignedCommand);
  }

  setUpAll(() async {
    cloud = await E2eCloud.start(pairLimit: 100);
    desk = await E2eDesktop.link(cloud);
    final perms = ['mobile_admin_access', 'dashboard_sales_today', 'sales_return_approve'];
    final r = await desk.pushUsers([
      await desk.userJson(owner, 'cqowner', permissions: perms),
      await desk.userJson(other, 'cqother', permissions: perms),
    ]);
    expect(r.status, 200, reason: '$r');
  });
  tearDownAll(() => cloud.stop());

  test('أمر حقيقي: queued ثم done ثم يظهر في commandHistory بحالته، ولا يراه غيره', () async {
    final key = await PayloadSigner.fromSeed(PayloadSigner.newSeed());
    final mine = await signedIn(owner, 'cqowner');
    final theirs = await signedIn(other, 'cqother');

    final sent = await send(mine, key, owner, 4101);
    expect(sent.status, RemoteStatus.queued);
    await send(theirs, key, other, 4102);

    // queued في السجل.
    var page = await mine.commandHistory();
    expect(page.items.length, 1, reason: 'أوامري فقط');
    final entry = page.items.single;
    expect(entry.status, RemoteStatus.queued);
    expect(entry.type, 'approve.sales_return_draft');
    expect(entry.params, {'draftId': 4101, 'branchId': 2});
    expect(entry.deliveredAt, isNull);
    final cmdId = entry.id;

    // المكتب يسحب ثم يرد done.
    final next = await cloud.call('GET', '/desktop/relay/next?waitMs=0', headers: desk.headers);
    expect(next.status, 200, reason: '$next');
    expect((next.json['items'] as List).map((e) => (e as Map)['id']), contains(cmdId));
    page = await mine.commandHistory();
    expect(page.items.single.status, RemoteStatus.delivered);
    final res = await cloud.call(
      'POST',
      '/desktop/relay/results',
      headers: desk.headers,
      body: {
        'results': [
          {'id': cmdId, 'status': 'done', 'payload': {'id': 4101, 'customer': 'must-not-leak'}},
        ],
      },
    );
    expect(res.status, 200, reason: '$res');

    final polled = await mine.pollCommand(cmdId, wait: Duration.zero);
    expect(polled.status, RemoteStatus.done);

    page = await mine.commandHistory();
    final done = page.items.single;
    expect(done.id, cmdId);
    expect(done.status, RemoteStatus.done);
    expect(done.result, {'id': 4101});
    expect(done.deliveredAt, isNotNull);
    expect(page.hasMore, isFalse);
    expect(page.skipped, 0);

    // الآخر لا يرى إلا أمره.
    final others = await theirs.commandHistory();
    expect(others.items.length, 1);
    expect(others.items.single.id, isNot(cmdId));
    expect(others.items.single.params['draftId'], 4102);
  });

  test('جلسة منتهية/غير صالحة على السجل ⇒ ApiError unauthorized', () async {
    final c = await signedIn(owner, 'cqowner');
    c.credentials = c.credentials.copyWith(sessionToken: 'garbage');
    await expectLater(
      c.commandHistory(),
      throwsA(isA<ApiError>().having((e) => e.kind, 'kind', ApiErrorKind.unauthorized)),
    );
  });

  test('يومان من اللقطات اليومية يظهران في snapshotHistory وكلٌّ منهما يمر verifySnapshot', () async {
    final c = await signedIn(owner, 'cqowner');
    final verifier = PayloadVerifier.fromBase64(desk.publicKey);
    final today = DateTime.now().toUtc();
    final yesterday = today.subtract(const Duration(days: 1));
    final pushed = await desk.pushSnapshots([
      await desk.signed(SnapshotKinds.kpiToday, {'netSales': '20.000'}, scope: 'branch:2', asOf: today),
      await desk.signed(SnapshotKinds.kpiToday, {'netSales': '10.000'}, scope: 'branch:2', asOf: yesterday),
      await desk.signed(SnapshotKinds.kpiToday, {'netSales': '99.000'}, scope: 'branch:3', asOf: today),
    ]);
    expect(pushed.status, 200, reason: '$pushed');

    final days = await c.snapshotHistory(kind: SnapshotKinds.kpiToday, branch: 2);
    expect(days.length, 2);
    expect([for (final d in days) (d.snapshot.payload as Map)['netSales']], ['10.000', '20.000']);
    expect(days.first.day, yesterday.toIso8601String().substring(0, 10));
    expect(days.last.day, today.toIso8601String().substring(0, 10));
    for (final d in days) {
      expect(await verifySnapshot(d.snapshot, verifier), isTrue, reason: d.day);
    }

    // القراءة العادية لا تتأثر: صف واحد (الأحدث) و find يعمل.
    final latest = await c.verifiedSnapshots(verifier, kinds: [SnapshotKinds.kpiToday], branchId: 2);
    expect(latest.items.length, 1);
    expect((latest.find(SnapshotKinds.kpiToday, 'branch:2')!.payload as Map)['netSales'], '20.000');
  });

  test('النطاق all: المالك غير المقيَّد يحصل على صفوفه الموقَّعة والمقيَّد بفرع لا يحصل عليها', () async {
    final verifier = PayloadVerifier.fromBase64(desk.publicKey);
    final today = DateTime.now().toUtc();
    final yesterday = today.subtract(const Duration(days: 1));
    await desk.pushUsers([
      await desk.userJson('cq-restricted', 'cqrestricted',
          permissions: ['mobile_admin_access', 'dashboard_sales_today'], branchScope: [2]),
    ]);
    expect(
      (await desk.pushSnapshots([
        await desk.signed(SnapshotKinds.kpiToday, {'netSales': '70.000'}, asOf: today),
        await desk.signed(SnapshotKinds.kpiToday, {'netSales': '60.000'}, asOf: yesterday),
      ])).status,
      200,
    );
    final unrestricted = await signedIn(owner, 'cqowner');
    final days = await unrestricted.snapshotHistory(kind: SnapshotKinds.kpiToday, allBranches: true);
    expect([for (final d in days) (d.snapshot.payload as Map)['netSales']], ['60.000', '70.000']);
    for (final d in days) {
      expect(d.snapshot.scope, 'all');
      expect(await verifySnapshot(d.snapshot, verifier), isTrue, reason: d.day);
    }
    final restricted = await signedIn('cq-restricted', 'cqrestricted');
    expect(await restricted.snapshotHistory(kind: SnapshotKinds.kpiToday, allBranches: true), isEmpty);
  });
}
