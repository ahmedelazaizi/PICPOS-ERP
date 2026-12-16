// Defect 367 — BOTH ENDS over a real loopback socket: the REAL host (production
// router + middleware, LanHost harness) and the REAL phone client
// (M1PosApiClient / HttpApiTransport / ApiError.fromResponse), with the
// cashier tablet's own gate decision (`posApprovalVerdict`, pure Dart, loaded
// from mobile_pos by path).
//
//  * a CONDITIONAL grant is refused with `"code":"approval_required"` ⇒ the
//    tablet shows the manager-approval dialog, and the manager's proof then
//    lets the operation through;
//  * a user with NO grant at all is refused WITHOUT that code ⇒ the tablet
//    shows no dialog (the host would refuse the proof anyway) but the plain
//    role message;
//  * the host's refusal wording is the contract the tablet reads: a change to
//    it fails here.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';

// The tablet's gate is pure Dart; the root package cannot depend on picpos_pos.
// ignore: avoid_relative_lib_imports
import '../../mobile_pos/lib/sales/pos_approval_gate.dart';
import '../helpers/lan_host_harness.dart';

const _op = 'pos_expense';
const _approverPw = 'Appr#Strong123';

void main() {
  late LanHost host;
  late HostFixture fx;
  late LanDevice req;
  late HttpApiTransport http;
  late ApiCredentials creds;
  late M1PosApiClient phone;
  late int condRole;
  late int plainRole;
  final devices = <LanDevice>[];
  const headers = ApiHeaderBuilder(appVersion: 'test');

  setUp(() async {
    ApprovalProofStore.resetForTesting();
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    final base = await host.serve();
    final raw = host.overHttp(base);

    final perms = await host.db.getAllPermissions();
    final approverRole = await host.db.into(host.db.roles).insert(
        RolesCompanion.insert(name: 'معتمد (gate both ends)'));
    await host.db.setRolePermissions(
        approverRole, [for (final p in perms) if (p.code == _op) p.id]);
    final approverId = await host.db.createUser(
        username: 'appr', password: _approverPw, displayName: 'Approver', roleId: approverRole);
    await host.db.setUserBranchAccess(approverId, [fx.branch1, fx.branch2]);

    final opId = perms.firstWhere((p) => p.code == _op).id;
    condRole = await host.db.into(host.db.roles).insert(
        RolesCompanion.insert(name: 'كاشير مشروط (gate both ends)'));
    await host.db.setRolePermissions(condRole, [opId],
        modes: {opId: PermissionCodes.grantConditional});
    plainRole = (await (host.db.select(host.db.users)
              ..where((u) => u.id.equals(fx.cashierB2Id)))
            .getSingle())
        .roleId!;

    req = LanDevice(raw, 'c-b2', rolesFrom: host.db);
    devices.add(req);
    expect((await req.pair((await host.issue(kind: 'client', branchId: fx.branch2)).code)).status, 200);
    expect((await req.login('b2cashier', HostFixture.b2Pw)).status, 200);

    http = HttpApiTransport(
      kind: TransportKind.lan,
      baseUri: Uri.parse(base),
      policy: UrlPolicy.development,
    );
    creds = ApiCredentials(
      deviceId: 'c-b2',
      deviceToken: req.deviceToken,
      sessionToken: req.session,
    );
    phone = M1PosApiClient(transport: http, headers: headers, credentials: creds);
  });

  tearDown(() async {
    http.close();
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  Future<void> giveRole(int roleId) => (host.db.update(host.db.users)
        ..where((u) => u.id.equals(fx.cashierB2Id)))
      .write(UsersCompanion(roleId: Value(roleId)));

  /// The phone's `submit(proof)` closure: a real POST that guards the
  /// operation, failing with the same [M1PosApiError] the app sees.
  Future<void> expense(String gid, String? proof) async {
    try {
      await http.send(ApiRequest(
        'POST',
        '/api/expenses',
        headers: {
          ...headers.build(creds, idempotencyKey: gid),
          'x-approval-proof': ?proof,
        },
        body: {
          'amount': 40,
          'category': 'gate',
          'globalId': gid,
          'userId': fx.cashierB2Id,
        },
      ));
    } on ApiError catch (e) {
      throw M1PosApiError(e);
    }
  }

  /// `withPosApproval` as the tablet runs it, with the dialog replaced by a
  /// counter and the manager typing the right credentials.
  Future<({int dialogs, Object? failure})> tablet(String gid) async {
    var dialogs = 0;
    try {
      await expense(gid, null);
      return (dialogs: dialogs, failure: null);
    } on M1PosApiError catch (error) {
      switch (posApprovalVerdict(error)) {
        case PosApprovalVerdict.passThrough:
          return (dialogs: dialogs, failure: error);
        case PosApprovalVerdict.roleDenied:
          return (dialogs: dialogs, failure: posRoleDeniedError(error));
        case PosApprovalVerdict.askManager:
          dialogs++;
          final proof = await phone.grantApproval(
              permission: permissionFromErrorCode(error.code)!,
              username: 'appr',
              password: _approverPw);
          try {
            await expense(gid, proof);
            return (dialogs: dialogs, failure: null);
          } on M1PosApiError catch (again) {
            return (dialogs: dialogs, failure: again);
          }
      }
    }
  }

  test('conditional grant: host says approval_required, the dialog opens, the proof works', () async {
    await giveRole(condRole);
    final wire = await req.post('/api/expenses',
        {'amount': 40, 'category': 'gate', 'globalId': 'wire-1', 'userId': fx.cashierB2Id});
    expect(wire.status, 403);
    expect(wire.json['code'], 'approval_required');
    expect(wire.json['error'], contains('manager approval required'));

    final r = await tablet('gid-cond');
    expect(r.dialogs, 1, reason: 'the approval dialog must open');
    expect(r.failure, isNull, reason: 'the manager\'s proof completes the operation');
  });

  test('no grant at all: host sends no code, NO dialog, plain role message', () async {
    await giveRole(plainRole);
    final wire = await req.post('/api/expenses',
        {'amount': 40, 'category': 'gate', 'globalId': 'wire-2', 'userId': fx.cashierB2Id});
    expect(wire.status, 403);
    expect(wire.json.containsKey('code'), isFalse);
    expect(wire.json['error'], isNot(contains('manager approval required')));
    expect(wire.json['error'], contains('lacks permission: $_op'));

    final r = await tablet('gid-none');
    expect(r.dialogs, 0, reason: 'a dialog could never help this user');
    final failure = r.failure as M1PosApiError;
    expect(failure.code, posRoleDeniedCode);
    expect(failure.error.status, 403);
  });

  test('why the dialog is a dead end: a valid manager proof does not lift «no grant»', () async {
    await giveRole(plainRole);
    final proof = await phone.grantApproval(
        permission: _op, username: 'appr', password: _approverPw);
    Object? failure;
    try {
      await expense('gid-dead', proof);
    } on M1PosApiError catch (e) {
      failure = e;
    }
    expect(failure, isA<M1PosApiError>());
    expect((failure! as M1PosApiError).error.status, 403);
    expect((failure as M1PosApiError).error.bodyCode, isNull);
  });

  test('the same user, once conditional, gets the dialog again (the verdict follows the host)', () async {
    await giveRole(plainRole);
    expect((await tablet('gid-a')).dialogs, 0);
    await giveRole(condRole);
    expect((await tablet('gid-b')).dialogs, 1);
  });
}
