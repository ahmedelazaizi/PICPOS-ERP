// S-EXP-2 over the production host (decision ق-4 + defect 323):
//   * the APPROVER of a reversal must hold the expense's branch scope, checked
//     before the proof is consumed;
//   * the reversal document is pullable by the clients (`last_modified_at`);
//   * the shift report shows the reversal as its own line («عكس مصروف»), never
//     as a receipt, and the expense / reversal pair is not counted twice;
//   * a CONDITIONAL grant holder can reverse with ONE proof (consumed once).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/activity_logger.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/audit_log.dart';

import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

const _perm = PermissionCodes.posExpenseDelete;

void main() {
  late LanHost host;
  late HostFixture fx;
  late Transport http;
  late int safeId;
  late int execId;
  late int outsideApproverId;
  late int execShiftId;
  late LanDevice exec;
  final devices = <LanDevice>[];
  var gidSeq = 0;
  const execPw = 'Exec#Strong123';
  const approverPw = 'Appr#Strong123';

  Future<int> mkUser(String name, String pw, List<int> branches) async {
    final perms = await host.db.getAllPermissions();
    final roleId = await host.db.into(host.db.roles).insert(
        RolesCompanion.insert(name: 'دور $name (test2)'));
    await host.db.setRolePermissions(roleId, [
      for (final p in perms)
        if (p.code == _perm) p.id
    ]);
    final id = await host.db.createUser(
        username: name, password: pw, displayName: name, roleId: roleId);
    await host.db.setUserBranchAccess(id, branches);
    return id;
  }

  setUp(() async {
    ApprovalProofStore.resetForTesting();
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    await host.db.syncDefaultAccounts();
    AuditLog.configure(ActivityLogger(host.db));
    http = host.overHttp(await host.serve());
    safeId = (await host.db.getDefaultSafeByType('cash'))!.id;
    await (host.db.update(host.db.safes)..where((s) => s.id.equals(safeId)))
        .write(SafesCompanion(branchId: Value(fx.branch1)));
    execId = await mkUser('exec', execPw, [fx.branch1]);
    await mkUser('appr', approverPw, [fx.branch1, fx.branch2]);
    outsideApproverId = await mkUser('outside', 'Outs#Strong123', [fx.branch2]);
    await giveTill(host.db, execId);
    execShiftId = await host.db.openShift(execId, 0, branchId: fx.branch1);
    exec = LanDevice(http, 'dev-exec', rolesFrom: host.db);
    devices.add(exec);
    expect(
        (await exec.pair((await host.issue(kind: 'client', branchId: fx.branch1)).code))
            .status,
        200);
    expect((await exec.login('exec', execPw)).status, 200);
  });

  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  Future<int> expense({double amount = 100}) => host.db.createPaymentVoucher(
        amount: amount,
        category: 'other_expense',
        safeId: safeId,
        userId: execId,
        globalId: 'tax2-exp-${++gidSeq}',
      );

  Future<void> closeShift() => (host.db.update(host.db.shifts)
        ..where((s) => s.id.equals(execShiftId)))
      .write(ShiftsCompanion(
          status: const Value('closed'),
          endTime: Value(DateTime.now().add(const Duration(seconds: 1)))));

  Future<List<SafeTransactionData>> reversalsOf(int id) =>
      (host.db.select(host.db.safeTransactions)
            ..where((t) =>
                t.referenceType.equals('expense_reversal') &
                t.referenceId.equals(id)))
          .get();

  Future<List<ActivityLog>> used() => (host.db.select(host.db.activityLogs)
        ..where((l) => l.action.equals(ApprovalProofStore.useAction)))
      .get();

  Future<String> grantProof() async => (await exec.post('/api/approvals/grant', {
        'permission': _perm,
        'username': 'appr',
        'password': approverPw,
      }))
          .json['proof'] as String;

  Future<ApiResp> del(int id, {String? proofToken, String? idem}) =>
      exec.transport(
        'DELETE',
        '/api/expenses/$id',
        {
          ...exec.headers(),
          'x-idempotency-key': ?idem,
          'x-approval-proof': ?proofToken,
        },
        jsonEncode({'reason': 'مصروف مكرر'}),
      );

  group('approver branch scope (ق-4 · 1)', () {
    test('an approver outside the expense branch is refused and the proof is '
        'NOT consumed; an in-scope approver then succeeds', () async {
      final id = await expense();
      await closeShift();
      final outside = ApprovalProof.mint(
          permission: _perm, requesterId: execId, approverId: outsideApproverId)!;
      final r = await del(id, proofToken: outside, idem: 'o1');
      expect([r.status, r.code], [403, 'approver_branch_scope_denied'],
          reason: '$r');
      expect(await reversalsOf(id), isEmpty);
      expect(await used(), isEmpty, reason: 'proof was not burnt');

      final ok = await del(id, proofToken: await grantProof(), idem: 'o2');
      expect(ok.status, 200, reason: '$ok');
      expect(await reversalsOf(id), hasLength(1));
    });
  });

  group('sync (ق-4 · 2)', () {
    test('the reversal document is stamped and the delta pull serves it',
        () async {
      final id = await expense(amount: 250);
      await closeShift();
      expect((await del(id, proofToken: await grantProof(), idem: 's1')).status,
          200);
      final rev = (await reversalsOf(id)).single;
      expect(rev.lastModifiedAt, isNotNull);

      final pull = await exec.get('/api/sync/pull?table=safe_transactions&since=0');
      expect(pull.status, 200, reason: '$pull');
      final rows = (pull.json['data'] ?? pull.json['rows'] ?? pull.json['items'])
          as List?;
      expect(rows, isNotNull, reason: '${pull.json.keys}');
      expect(
          [for (final r in rows!) (r as Map)['global_id'] ?? r['globalId']],
          contains(rev.globalId));
    });
  });

  group('shift report (ق-4 · 3)', () {
    test('the reversal is its own line, not a receipt; the drawer expects the '
        'money back once', () async {
      final id = await expense(amount: 250);
      await closeShift();
      // A new shift of the executor: the original belongs to the closed one.
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await giveTill(host.db, execId);
      final shift2 = await host.db.openShift(execId, 0, branchId: fx.branch1);
      final start2 = (await (host.db.select(host.db.shifts)
                ..where((s) => s.id.equals(shift2)))
              .getSingle())
          .startTime;
      expect((await del(id, proofToken: await grantProof(), idem: 'r1')).status,
          200);

      final a = await host.db.getShiftClosingAggregates(
        userId: execId,
        includeAllUsers: false,
        shiftStart: start2,
        openingBalance: 0,
        shiftId: shift2,
      );
      expect(a.expenseReversalCount, 1);
      expect(a.expenseReversalCash, closeTo(250, 0.001));
      expect(a.receiptCount, 0, reason: 'not a receipt voucher');
      expect(a.receiptCash, 0);
      expect(a.expensesCount, 0, reason: 'the original stays in its shift');
      expect(a.drawerExpectedCash, closeTo(250, 0.001));
      expect(a.systemCash, closeTo(250, 0.001));
      expect(a.userScopeSystemCash, closeTo(250, 0.001));
      expect(a.otherUsersCashNet, closeTo(0, 0.001));
    });
  });

  group('defect 323: one proof, one consumption', () {
    test('a CONDITIONAL grant holder reverses with a single proof and no '
        'idempotency key', () async {
      // exec holds the delete permission CONDITIONALLY: the global gate
      // consumes the proof; the policy must not consume it a second time.
      final perm = await (host.db.select(host.db.permissions)
            ..where((p) => p.code.equals(_perm)))
          .getSingle();
      final roleId = (await (host.db.select(host.db.users)
                ..where((u) => u.id.equals(execId)))
              .getSingle())
          .roleId!;
      await (host.db.update(host.db.rolePermissions)
            ..where((r) => r.roleId.equals(roleId) & r.permissionId.equals(perm.id)))
          .write(const RolePermissionsCompanion(
              grantMode: Value(PermissionCodes.grantConditional)));
      final id = await expense();
      await closeShift();

      final r = await del(id, proofToken: await grantProof()); // no idem key
      expect(r.status, 200, reason: '$r');
      expect(await reversalsOf(id), hasLength(1));
      expect(await used(), hasLength(1), reason: 'consumed exactly once');
    });
  });
}
