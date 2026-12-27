import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value, Variable;
import 'package:picpos_erp/data/database/database.dart';
import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late LanHost host;
  late HostFixture fixture;
  late LanDevice pos;

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    final permissions = await host.db.getAllPermissions();
    await host.db.setRolePermissions(
      fixture.mgrRoleId,
      permissions
          .where((p) => {'pos_access', 'pos_shift_open'}.contains(p.code))
          .map((p) => p.id)
          .toList(),
    );
    await giveTill(host.db, fixture.mgrId);
    final base = await host.serve();
    pos = LanDevice(
      host.overHttp(base),
      'shift-race-pos-${DateTime.now().microsecondsSinceEpoch}',
      rolesFrom: host.db,
    );
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    final paired = await pos.pair(
      offer.code,
      kind: 'pos',
      branchId: fixture.branch1,
    );
    expect(paired.status, 200, reason: '$paired');
    final loggedIn = await pos.login('mgr1', HostFixture.mgrPw);
    expect(loggedIn.status, 200, reason: '$loggedIn');
  });

  tearDown(() async {
    await pos.dispose();
    await host.close();
  });

  test('parallel open claims create at most one user+branch shift', () async {
    Future<ApiResp> open(String gid, String key) => pos.transport(
      'POST',
      '/api/m1/pos/shifts/open',
      {...pos.headers(), 'x-idempotency-key': key},
      jsonEncode({'globalId': gid, 'openingBalance': 0}),
    );
    final results = await Future.wait([
      open('race-shift-a', 'race-key-a'),
      open('race-shift-b', 'race-key-b'),
    ]);
    expect(results.map((r) => r.status), everyElement(anyOf(200, 201, 409)));
    expect(
      await host.db
          .customSelect(
            "SELECT COUNT(*) AS n FROM shifts WHERE user_id = ? AND branch_id = ? AND status = 'open'",
            variables: [
              Variable.withInt(fixture.mgrId),
              Variable.withInt(fixture.branch1),
            ],
          )
          .getSingle()
          .then((row) => row.data['n']),
      lessThanOrEqualTo(1),
    );
  });
}
