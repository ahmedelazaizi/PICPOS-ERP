// CON-AA (defect 374): the day of a daily snapshot is the office-local `day`
// the office signed inside the payload; without it (older office) or with an
// unusable one, the UTC date of the signed `asOf`, as before.
import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  late PayloadSigner signer;
  late PayloadVerifier verifier;

  setUp(() async {
    signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => i + 4));
    verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64());
  });

  Future<Map<String, Object?>> row(
    DateTime asOf,
    Map<String, Object?> data, {
    String scope = 'all',
  }) => buildSignedSnapshot(
    signer,
    kind: SnapshotKinds.kpiToday,
    scope: scope,
    asOf: asOf,
    data: data,
  );

  SignedPayload sp(DateTime asOf, Object? payload) => SignedPayload(
    kind: SnapshotKinds.kpiToday,
    scope: 'all',
    asOf: asOf,
    payload: payload,
    signature: 'x',
  );

  group('SnapshotDay.dayOf', () {
    // 01:22 Cairo on 17 Dec is 23:22 UTC on the 16th.
    final asOf = DateTime.utc(2026, 12, 16, 23, 22);

    test('uses the signed local day, even a day ahead of the UTC date', () {
      expect(SnapshotDay.dayOf(sp(asOf, {'netSales': '1', 'day': '2026-12-17'})), '2026-12-17');
      expect(SnapshotDay.dayOf(sp(asOf, {'day': '2026-12-16'})), '2026-12-16');
    });

    test('older office (no day) or unusable day falls back to the UTC date of asOf', () {
      for (final payload in <Object?>[
        {'netSales': '1'},
        {'day': null},
        {'day': ''},
        {'day': 'garbage'},
        {'day': '2026-12-17 '},
        {'day': '2026-13-01'},
        {'day': '2026-02-30'},
        {'day': '20261217'},
        {'day': 20261217},
        {'day': '2026-12-20'},
        {'day': '2026-12-13'},
        {'day': '1999-01-01'},
        'not a map',
        null,
        [1, 2],
      ]) {
        expect(SnapshotDay.dayOf(sp(asOf, payload)), '2026-12-16', reason: '$payload');
      }
    });

    test('the two-day tolerance is inclusive', () {
      expect(SnapshotDay.dayOf(sp(asOf, {'day': '2026-12-18'})), '2026-12-18');
      expect(SnapshotDay.dayOf(sp(asOf, {'day': '2026-12-14'})), '2026-12-14');
      expect(SnapshotDay.dayOf(sp(asOf, {'day': '2026-12-19'})), '2026-12-16');
    });
  });

  test('snapshotHistory keeps two local days that share one UTC date apart', () async {
    final noon16 = DateTime.utc(2026, 12, 16, 10); // 12:00 Cairo, 16th
    final late16 = DateTime.utc(2026, 12, 16, 23, 22); // 01:22 Cairo, 17th
    final rows = [
      await row(noon16, {'netSales': '20.000', 'day': '2026-12-16'}),
      await row(late16, {'netSales': '30.000', 'day': '2026-12-17'}),
    ];
    final client = CloudManageClient(
      transport: FakeTransport(
        TransportKind.cloud,
        handler: (_) => ApiResponse(200, jsonEncode({'items': rows})),
      ),
      headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );
    final days = await client.snapshotHistory(kind: SnapshotKinds.kpiToday, allBranches: true);
    expect([for (final d in days) d.day], ['2026-12-16', '2026-12-17']);
    expect([for (final d in days) (d.snapshot.payload as Map)['netSales']], ['20.000', '30.000']);
    for (final d in days) {
      expect(await verifySnapshot(d.snapshot, verifier), isTrue);
    }
  });

  test('an older office (no day) still yields the UTC days it always did', () async {
    final rows = [
      await row(DateTime.utc(2026, 12, 15, 10), {'netSales': '1.000'}),
      await row(DateTime.utc(2026, 12, 16, 10), {'netSales': '2.000'}),
    ];
    final client = CloudManageClient(
      transport: FakeTransport(
        TransportKind.cloud,
        handler: (_) => ApiResponse(200, jsonEncode({'items': rows})),
      ),
      headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
      credentials: const ApiCredentials(deviceId: 'd', deviceToken: 't', sessionToken: 's'),
    );
    final days = await client.snapshotHistory(kind: SnapshotKinds.kpiToday, allBranches: true);
    expect([for (final d in days) d.day], ['2026-12-15', '2026-12-16']);
  });
}
