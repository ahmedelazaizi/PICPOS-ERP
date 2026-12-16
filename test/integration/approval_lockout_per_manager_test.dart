@Timeout(Duration(minutes: 3))
library;

// CON-H (owner decision 16-12-2026) — the approval lock is PER MANAGER, not
// per cashier. Real production router over a loopback socket (LanHost).
//
//  * five wrong attempts on manager A lock A (429 + retryAfterSeconds); the
//    SAME cashier still approves with manager B;
//  * a right password on a locked A stays refused until the window ends;
//  * the window ending unlocks A (fake clock);
//  * the wider per-cashier ceiling (20) stops a cashier trying many names, and
//    only at 20 (never after 5 on one manager);
//  * two cashiers do not affect each other's ceiling;
//  * a name that does not exist locks after 5 like a real one, same reply shape.
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_approval_handler.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/api/server_login_throttle.dart';

import '../helpers/lan_host_harness.dart';

const _op = 'pos_expense';
const _pwA = 'ApprA#Strong123';
const _pwB = 'ApprB#Strong123';
const _pwC2 = 'Cash2#Strong123';

void main() {
  late LanHost host;
  late HostFixture fx;
  late LanDevice cashier1; // b2cashier
  late LanDevice cashier2; // second cashier, other device
  final devices = <LanDevice>[];

  Future<int> approver(String name, String pw, int roleId) async {
    final id = await host.db.createUser(
        username: name, password: pw, displayName: name, roleId: roleId);
    await host.db.setUserBranchAccess(id, [fx.branch1, fx.branch2]);
    return id;
  }

  setUp(() async {
    ServerLoginThrottle.reset();
    ApprovalProofStore.resetForTesting();
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    final raw = host.overHttp(await host.serve());

    final perms = await host.db.getAllPermissions();
    final roleId = await host.db.into(host.db.roles).insert(
        RolesCompanion.insert(name: 'معتمد (per manager)'));
    await host.db.setRolePermissions(
        roleId, [for (final p in perms) if (p.code == _op) p.id]);
    await approver('mgra', _pwA, roleId);
    await approver('mgrb', _pwB, roleId);

    final plain = await (host.db.select(host.db.roles)
          ..where((r) => r.name.equals('موظف فرع (test)')))
        .getSingle();
    final c2 = await host.db.createUser(
        username: 'b2cashier2',
        password: _pwC2,
        displayName: 'B2 second',
        roleId: plain.id);
    await host.db.setUserBranchAccess(c2, [fx.branch2]);

    cashier1 = LanDevice(raw, 'c-one', rolesFrom: host.db);
    cashier2 = LanDevice(raw, 'c-two', rolesFrom: host.db);
    devices.addAll([cashier1, cashier2]);
    expect((await cashier1.pair((await host.issue(kind: 'client', branchId: fx.branch2)).code)).status, 200);
    expect((await cashier1.login('b2cashier', HostFixture.b2Pw)).status, 200);
    expect((await cashier2.pair((await host.issue(kind: 'client', branchId: fx.branch2)).code)).status, 200);
    expect((await cashier2.login('b2cashier2', _pwC2)).status, 200);
  });

  tearDown(() async {
    ServerLoginThrottle.reset(); // also restores the real clock
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  Future<ApiResp> grant(LanDevice who, String user, String pw) => who.post(
      '/api/approvals/grant',
      {'permission': _op, 'username': user, 'password': pw});

  Future<void> wrong(LanDevice who, String user, int n) async {
    for (var i = 0; i < n; i++) {
      final r = await grant(who, user, 'wrong-$i');
      expect([r.status, r.code], [401, 'invalid_credentials'], reason: '$user #$i');
    }
  }

  void expectLocked(ApiResp r) {
    expect([r.status, r.code], [429, 'locked_out'], reason: '$r');
    expect(r.json['retryAfterSeconds'], isA<int>());
    expect(r.json['retryAfterSeconds'] as int, inInclusiveRange(1, 900));
  }

  test('(a) 5 wrong on A lock A; the same cashier still approves with B', () async {
    await wrong(cashier1, 'mgra', ServerLoginThrottle.maxAttempts);
    expectLocked(await grant(cashier1, 'mgra', _pwA));
    final viaB = await grant(cashier1, 'mgrb', _pwB);
    expect(viaB.status, 200, reason: '$viaB');
    expect(viaB.json['proof'], isNotEmpty);
  });

  test('(a2) a locked manager is locked for another cashier too (per manager)', () async {
    await wrong(cashier1, 'mgra', ServerLoginThrottle.maxAttempts);
    expectLocked(await grant(cashier2, 'mgra', _pwA));
    expect((await grant(cashier2, 'mgrb', _pwB)).status, 200);
  });

  test('(b) a right password after 5 wrong stays locked until the window ends', () async {
    var now = DateTime(2026, 12, 20, 9);
    ServerLoginThrottle.setClockForTesting(() => now);
    await wrong(cashier1, 'mgra', ServerLoginThrottle.maxAttempts);
    expectLocked(await grant(cashier1, 'mgra', _pwA));
    now = now.add(ServerLoginThrottle.lockoutDuration - const Duration(seconds: 5));
    final still = await grant(cashier1, 'mgra', _pwA);
    expectLocked(still);
    expect(still.json['retryAfterSeconds'] as int, inInclusiveRange(1, 5));
  });

  test('(c) the window ending unlocks A', () async {
    var now = DateTime(2026, 12, 20, 9);
    ServerLoginThrottle.setClockForTesting(() => now);
    await wrong(cashier1, 'mgra', ServerLoginThrottle.maxAttempts);
    expectLocked(await grant(cashier1, 'mgra', _pwA));
    now = now.add(ServerLoginThrottle.lockoutDuration);
    final ok = await grant(cashier1, 'mgra', _pwA);
    expect(ok.status, 200, reason: '$ok');
  });

  test('(d) 20 wrong spread over many names lock the CASHIER, not before', () async {
    // 19 failures, never more than 4 on one name: nobody is locked yet.
    for (final n in ['n1', 'n2', 'n3', 'n4']) {
      await wrong(cashier1, n, 4);
    }
    await wrong(cashier1, 'n5', 3);
    // The ceiling is still open: both managers approve (success does NOT reset
    // the ceiling, so it cannot be used to interleave away the guess count).
    expect((await grant(cashier1, 'mgrb', _pwB)).status, 200);
    // The 20th failure closes it.
    await wrong(cashier1, 'n6', 1);
    expectLocked(await grant(cashier1, 'mgra', _pwA));
    expectLocked(await grant(cashier1, 'mgrb', _pwB));
  });

  test('(d2) the ceiling is the number the owner approved', () {
    expect(kRequesterCeiling, 20);
    expect(kRequesterCeiling, greaterThan(ServerLoginThrottle.maxAttempts));
  });

  test('(e) two cashiers do not affect each other', () async {
    for (final n in ['n1', 'n2', 'n3', 'n4', 'n5']) {
      await wrong(cashier1, n, 4);
    }
    expectLocked(await grant(cashier1, 'mgrb', _pwB));
    final other = await grant(cashier2, 'mgrb', _pwB);
    expect(other.status, 200, reason: '$other');
  });

  test('(f) an unknown name locks after 5 like a real one, same reply shape', () async {
    final real = await grant(cashier1, 'mgra', 'wrong-x');
    final ghost = await grant(cashier1, 'ghost-name', 'wrong-x');
    expect(ghost.status, real.status);
    expect(ghost.json, real.json);
    await wrong(cashier1, 'mgra', ServerLoginThrottle.maxAttempts - 1);
    await wrong(cashier1, 'ghost-name', ServerLoginThrottle.maxAttempts - 1);
    final lockedReal = await grant(cashier1, 'mgra', _pwA);
    final lockedGhost = await grant(cashier1, 'GHOST-name', _pwA); // case-insensitive
    expectLocked(lockedReal);
    expectLocked(lockedGhost);
    expect(lockedGhost.json.keys.toSet(), lockedReal.json.keys.toSet());
    expect(lockedGhost.json['error'], lockedReal.json['error']);
  });

  test('a password-only guess (no name) keeps its own 5-failure lock', () async {
    for (var i = 0; i < ServerLoginThrottle.maxAttempts; i++) {
      final r = await cashier1.post(
          '/api/approvals/grant', {'permission': _op, 'password': 'guess-$i'});
      expect([r.status, r.code], [401, 'invalid_credentials']);
    }
    final r = await cashier1
        .post('/api/approvals/grant', {'permission': _op, 'password': 'guess-z'});
    expectLocked(r);
    // Naming a manager is a different, still-open channel.
    expect((await grant(cashier1, 'mgrb', _pwB)).status, 200);
  });

  test('locked_out is audited once per lock (per manager)', () async {
    await wrong(cashier1, 'mgra', ServerLoginThrottle.maxAttempts);
    for (var i = 0; i < 3; i++) {
      expectLocked(await grant(cashier1, 'mgra', _pwA));
    }
    final lines = [
      for (final l in await host.db.select(host.db.activityLogs).get())
        if (l.action == 'manager_approval_denied' &&
            l.description.contains('reason=locked_out'))
          l.description
    ];
    expect(lines, hasLength(1));
  });
}
