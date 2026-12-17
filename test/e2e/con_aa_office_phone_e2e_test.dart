// E2E (CON-AA), the whole contract end to end: the REAL desktop builder
// (`AdminSnapshotBuilder`, in-memory drift) builds and signs, the REAL cloud
// server (subprocess + Postgres) stores, and the phone reads with the real
// `CloudManageClient`.
//   1. `grossProfit` reaches only users who hold `dashboard_profit`, and only
//      inside `profit.*`.
//   2. A sale after local midnight appears under the office day (defect 374),
//      and the sum of the month's days equals «الشهر حتى اليوم».
//
// Run: flutter test test/e2e/con_aa_office_phone_e2e_test.dart --tags needs_postgres --run-skipped
// (the test database env TEST_DB_* is inherited by the server subprocess).
@Tags(['needs_postgres'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/admin_snapshots/admin_snapshot_builder.dart';

import 'support/e2e_cloud.dart';

const _password = 'mobile-pass-1';

void main() {
  late E2eCloud cloud;
  late Map<String, String> desk;
  late PayloadSigner signer;
  late PayloadVerifier verifier;
  late AppDatabase db;

  Future<CloudManageClient> phone(String gid, String username) async {
    final code = await cloud.call(
      'POST',
      '/desktop/admin-pairing-codes',
      headers: desk,
      body: {'userGlobalId': gid},
    );
    expect(code.status, 201, reason: '$code');
    final client = CloudManageClient(
      transport: HttpApiTransport(
        kind: TransportKind.cloud,
        baseUri: Uri.parse(cloud.url),
        policy: UrlPolicy.development,
      ),
      headers: const ApiHeaderBuilder(appVersion: '0.1.0+1'),
    );
    await client.pair(
      code: code.json['code'] as String,
      deviceId: newCommandId(),
      deviceName: 'E2E',
      appVersion: '0.1.0+1',
    );
    await client.login(username: username, password: _password);
    return client;
  }

  Future<Map<String, Object?>> user(String gid, String name, List<String> perms) async => {
    'globalId': gid,
    'username': name,
    'displayName': name,
    'mobileEnabled': true,
    'mobilePasswordHash': await hashMobilePassword(_password, iterations: 1000),
    'permissions': perms,
    'branchScope': <int>[],
    'version': 1,
  };

  setUpAll(() async {
    cloud = await E2eCloud.start(pairLimit: 100);
    desk = await cloud.desktopLink(cloud.companyA);
    signer = await PayloadSigner.fromSeed(PayloadSigner.newSeed());
    verifier = PayloadVerifier.fromBase64(await signer.publicKeyBase64());
    final key = await cloud.call(
      'POST',
      '/desktop/link/signing-key',
      headers: desk,
      body: {'publicKey': await signer.publicKeyBase64(), 'decimals': 3},
    );
    expect(key.status, 204, reason: '$key');
    final users = await cloud.call(
      'POST',
      '/desktop/users',
      headers: desk,
      body: {
        'users': [
          await user('aa-owner', 'aaowner', ['mobile_admin_access', 'dashboard_sales_today', 'dashboard_profit']),
          await user('aa-sales', 'aasales', ['mobile_admin_access', 'dashboard_sales_today']),
        ],
      },
    );
    expect(users.status, 200, reason: '$users');
    db = AppDatabase.forTesting();
  });
  tearDownAll(() async {
    await cloud.stop();
    await db.close();
  });

  // The scenario relative to the real clock (the cloud accepts an office `day`
  // only within ±2 days of the receive time): today at 01:22 local, plus the
  // two days before it while they are still in the same month.
  final today = DateTime.now();
  DateTime atHour(int back, int h, [int m = 0]) =>
      DateTime(today.year, today.month, today.day - back, h, m);
  String key(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final backs = [for (var b = 2; b >= 0; b--) if (atHour(b, 12).month == today.month) b];
  const sales = {2: 10.0, 1: 20.0, 0: 30.0};

  test('office builds and signs, cloud stores, phones read: profit only for profit holders; days and month agree', () async {
    await db.syncDefaultAccounts();
    final cash = (await db.getAccountByCode('1111'))!.id;
    final revenue = (await db.getAccountByCode('4121'))!.id;
    for (final b in backs) {
      final when = b == 0 ? atHour(0, 1, 22) : atHour(b, 12);
      await db.createJournalEntry(
        description: 'sale -$b',
        date: when,
        lines: [
          JournalLine(accountId: cash, debit: sales[b]!),
          JournalLine(accountId: revenue, credit: sales[b]!),
        ],
      );
    }

    // The office pushes at the end of each earlier day and at 01:30 today.
    final builder = AdminSnapshotBuilder(db, signer);
    for (final b in backs) {
      final at = b == 0 ? atHour(0, 1, 30) : atHour(b, 23);
      final built = await builder.buildKpis(at.toUtc());
      final pushed = await cloud.call('POST', '/desktop/snapshots', headers: desk, body: {'items': built});
      expect(pushed.status, 200, reason: '$pushed');
    }

    // (1) The sales-only phone never sees a profit figure, in any read.
    final salesOnly = await phone('aa-sales', 'aasales');
    final salesRead = await salesOnly.verifiedSnapshots(verifier);
    expect(salesRead.rejected, 0);
    expect(salesRead.items.map((i) => i.kind).toSet(), {SnapshotKinds.kpiToday, SnapshotKinds.kpiMonth});
    expect(jsonEncode([for (final i in salesRead.items) i.payload]), isNot(contains('grossProfit')));
    final salesHistory = await salesOnly.snapshotHistory(kind: SnapshotKinds.kpiToday, allBranches: true);
    expect(jsonEncode([for (final d in salesHistory) d.snapshot.payload]), isNot(contains('grossProfit')));
    expect(await salesOnly.snapshotHistory(kind: SnapshotKinds.profitToday, allBranches: true), isEmpty);

    // The owner of both codes gets it, from profit.* only.
    final owner = await phone('aa-owner', 'aaowner');
    final ownerRead = await owner.verifiedSnapshots(verifier);
    expect(ownerRead.rejected, 0);
    for (final item in ownerRead.items.where((i) => i.scope == 'all')) {
      expect((item.payload as Map).containsKey('grossProfit'), (item.kind ?? '').startsWith('profit.'), reason: item.kind);
    }
    final profitToday = ownerRead.find(SnapshotKinds.profitToday)!.payload as Map;
    expect(profitToday['grossProfit'], '30.000');
    expect(profitToday['day'], key(atHour(0, 12)));

    // (2) Every day sits under the office day; none is lost to a UTC collision.
    final days = await owner.snapshotHistory(kind: SnapshotKinds.kpiToday, allBranches: true);
    for (final d in days) {
      expect(await verifySnapshot(d.snapshot, verifier), isTrue, reason: d.day);
    }
    expect({for (final d in days) d.day: (d.snapshot.payload as Map)['netSales']}, {
      for (final b in backs) key(atHour(b, 12)): sales[b]!.toStringAsFixed(3),
    });
    final profitDays = await owner.snapshotHistory(kind: SnapshotKinds.profitToday, allBranches: true);
    expect([for (final d in profitDays) d.day], [for (final b in backs) key(atHour(b, 12))]);

    // The days of the month in the chart add up to «الشهر حتى اليوم».
    final month = (ownerRead.find(SnapshotKinds.kpiMonth)!.payload as Map)['netSales'];
    final sum = days
        .where((d) => d.day.startsWith('${today.year}-${today.month.toString().padLeft(2, '0')}-'))
        .fold<double>(0, (s, d) => s + double.parse('${(d.snapshot.payload as Map)['netSales']}'));
    expect(sum, closeTo(double.parse('$month'), 0.0005));
    expect(sum, closeTo(backs.fold<double>(0, (s, b) => s + sales[b]!), 0.0005));
  });
}
