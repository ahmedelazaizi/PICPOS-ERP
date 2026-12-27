// S-EXP over the production host: undoing an expense.
//   * own voucher inside the current open shift  -> cancelled (soft delete);
//   * closed shift / somebody else's voucher     -> REVERSED by a linked
//     document, the original stays, a second reversal is refused, and a signed
//     approval from an authorised user who is NOT the executor is required;
//   * reason mandatory, executor from the session, audited;
//   * branch scope, and only a real expense (never receipt / purchase / party).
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
  late int approverId;
  late int execShiftId;
  late LanDevice exec;
  final devices = <LanDevice>[];
  var gidSeq = 0;
  const execPw = 'Exec#Strong123';
  const approverPw = 'Appr#Strong123';

  Future<int> mkUser(String name, String pw, List<int> branches) async {
    final perms = await host.db.getAllPermissions();
    final roleId = await host.db.into(host.db.roles).insert(
        RolesCompanion.insert(name: 'دور $name (test)'));
    await host.db.setRolePermissions(roleId, [
      for (final p in perms)
        if (p.code == _perm) p.id
    ]);
    final id = await host.db.createUser(
        username: name, password: pw, displayName: name, roleId: roleId);
    await host.db.setUserBranchAccess(id, branches);
    return id;
  }

  Future<LanDevice> deviceFor(String user, String pw, int branch) async {
    final d = LanDevice(http, 'dev-$user', rolesFrom: host.db);
    devices.add(d);
    expect(
        (await d.pair((await host.issue(kind: 'client', branchId: branch)).code))
            .status,
        200);
    expect((await d.login(user, pw)).status, 200);
    return d;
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
    approverId = await mkUser('appr', approverPw, [fx.branch1, fx.branch2]);
    await giveTill(host.db, execId);
    execShiftId =
        await host.db.openShift(execId, 0, branchId: fx.branch1);
    exec = await deviceFor('exec', execPw, fx.branch1);
  });

  tearDown(() async {
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  Future<int> expense({int? user, double amount = 100, String cat = 'other_expense'}) =>
      host.db.createPaymentVoucher(
        amount: amount,
        category: cat,
        safeId: safeId,
        userId: user ?? execId,
        globalId: 'sec-exp-${++gidSeq}',
      );

  Future<void> closeShift() => (host.db.update(host.db.shifts)
        ..where((s) => s.id.equals(execShiftId)))
      .write(ShiftsCompanion(
          status: const Value('closed'),
          endTime: Value(DateTime.now().add(const Duration(seconds: 1)))));

  Future<double> balance() async => (await host.db.getSafeById(safeId))!.balance;

  Future<SafeTransactionData> row(int id) => (host.db.select(host.db.safeTransactions)
        ..where((t) => t.id.equals(id)))
      .getSingle();

  Future<String> proof() async => (await exec.post('/api/approvals/grant', {
        'permission': _perm,
        'username': 'appr',
        'password': approverPw,
      }))
          .json['proof'] as String;

  Future<ApiResp> del(int id, {String? reason = 'خطأ إدخال', String? proofToken, LanDevice? as, String idem = 'k'}) {
    final d = as ?? exec;
    return d.transport(
      'DELETE',
      '/api/expenses/$id',
      {...d.headers(), 'x-idempotency-key': '$idem-$id', 'x-approval-proof': ?proofToken},
      reason == null ? null : jsonEncode({'reason': reason}),
    );
  }

  Future<List<SafeTransactionData>> reversalsOf(int id) =>
      (host.db.select(host.db.safeTransactions)
            ..where((t) =>
                t.referenceType.equals('expense_reversal') &
                t.referenceId.equals(id)))
          .get();

  Future<List<ActivityLog>> audit(String action) => (host.db.select(host.db.activityLogs)
        ..where((l) => l.action.equals(action)))
      .get();

  group('inside the current open shift', () {
    test('own expense is cancelled with a reason; reason + executor audited',
        () async {
      final opening = await balance();
      final id = await expense();
      final r = await del(id, reason: 'مبلغ خاطئ');
      expect(r.status, 200, reason: '$r');
      expect((await row(id)).deletedAt, isNotNull);
      expect(await balance(), closeTo(opening, 0.001));
      expect(await reversalsOf(id), isEmpty);
      final a = await audit('expense_cancelled');
      expect(a, hasLength(1));
      expect(a.single.userId, execId);
      expect(a.single.newValue, contains('مبلغ خاطئ'));
    });

    test('no reason -> 422 reason_required, nothing changes', () async {
      final id = await expense();
      final before = await balance();
      for (final reason in [null, '   ']) {
        final r = await del(id, reason: reason);
        expect([r.status, r.code], [422, 'reason_required'], reason: '$r');
      }
      expect((await row(id)).deletedAt, isNull);
      expect(await balance(), closeTo(before, 0.001));
    });
  });

  group('closed shift: reverse, never delete', () {
    test('without approval -> 403 approval_required, nothing changes',
        () async {
      final id = await expense();
      await closeShift();
      final before = await balance();
      final r = await del(id);
      expect([r.status, r.code], [403, 'approval_required'], reason: '$r');
      expect((await row(id)).deletedAt, isNull);
      expect(await reversalsOf(id), isEmpty);
      expect(await balance(), closeTo(before, 0.001));
    });

    test('with an approval of a different authorised user: linked reversal '
        'document, the original stays, safe and ledger restored', () async {
      final opening = await balance();
      final id = await expense(amount: 250);
      await closeShift();
      final jeBefore = (await host.db.select(host.db.journalEntries).get()).length;

      final r = await del(id, reason: 'مصروف مكرر', proofToken: await proof());
      expect(r.status, 200, reason: '$r');

      final original = await row(id);
      expect(original.deletedAt, isNull, reason: 'the original is not deleted');
      final reversals = await reversalsOf(id);
      expect(reversals, hasLength(1));
      final rev = reversals.single;
      expect([rev.transactionType, rev.category, rev.amount],
          ['receipt', 'expense_reversal', 250.0]);
      expect(rev.globalId, '${original.globalId}-expense-reversal');
      expect(rev.userId, execId);
      expect(rev.description, contains('مصروف مكرر'));
      expect(await balance(), closeTo(opening, 0.001));
      expect((await host.db.select(host.db.journalEntries).get()).length,
          greaterThan(jeBefore),
          reason: 'mirror journal entry posted');
      final a = await audit('expense_reversed');
      expect(a, hasLength(1));
      expect(a.single.newValue, contains('"approver":$approverId'));
      expect(a.single.newValue, contains('مصروف مكرر'));
    });

    test('a second reversal is refused: 409 already_reversed', () async {
      final id = await expense();
      await closeShift();
      expect((await del(id, proofToken: await proof())).status, 200);
      final afterFirst = await balance();
      final again = await del(id, proofToken: await proof(), idem: 'k2');
      expect([again.status, again.code], [409, 'already_reversed'], reason: '$again');
      expect(await reversalsOf(id), hasLength(1));
      expect(await balance(), closeTo(afterFirst, 0.001));
    });

    test('no reason on a reversal -> 422', () async {
      final id = await expense();
      await closeShift();
      final r = await del(id, reason: null, proofToken: await proof());
      expect([r.status, r.code], [422, 'reason_required']);
      expect(await reversalsOf(id), isEmpty);
    });

    test('an approval minted for the executor himself is refused', () async {
      final id = await expense();
      await closeShift();
      final self = ApprovalProof.mint(
          permission: _perm, requesterId: execId, approverId: execId)!;
      final r = await del(id, proofToken: self);
      expect(r.status, 403, reason: '$r');
      expect(await reversalsOf(id), isEmpty);
    });

    test("another user's voucher is reversed, not cancelled", () async {
      final id = await expense(user: fx.cashierId);
      final noProof = await del(id);
      expect([noProof.status, noProof.code], [403, 'approval_required']);
      expect((await row(id)).deletedAt, isNull);
    });
  });

  group('scope and kind', () {
    test('a voucher of another branch safe is refused: 403 branch_scope_denied',
        () async {
      final id = await expense();
      final b2 = await mkUser('b2exec', 'B2#Exec12345', [fx.branch2]);
      expect(b2, isPositive);
      final dev = await deviceFor('b2exec', 'B2#Exec12345', fx.branch2);
      final r = await del(id, as: dev);
      expect([r.status, r.code], [403, 'branch_scope_denied'], reason: '$r');
      expect((await row(id)).deletedAt, isNull);
    });

    test('purchase payment, party payment, receipt and refund -> 409 not_an_expense',
        () async {
      final opening = await balance();
      Future<int> insert(String type, String cat,
              {String? ref, int? party}) =>
          host.db.into(host.db.safeTransactions).insert(
                SafeTransactionsCompanion.insert(
                  voucherNumber: 'K-$type-$cat-${ref ?? ''}-${party ?? ''}',
                  safeId: safeId,
                  transactionType: type,
                  category: cat,
                  amount: 50,
                  balanceAfter: opening,
                  referenceType: Value(ref),
                  referenceId: Value(ref == null ? null : 7),
                  partyId: Value(party),
                  userId: Value(execId),
                  globalId: Value('gid-$type-$cat-${ref ?? ''}-${party ?? ''}'),
                ),
              );
      final ids = [
        await insert('payment', 'expense', ref: 'purchase'),
        await insert('payment', 'expense', ref: 'op_expense'),
        await insert('payment', 'expense', party: 1),
        await insert('receipt', 'other'),
        await insert('payment', 'customer_refund'),
        await insert('payment', 'salaries'),
      ];
      for (final id in ids) {
        final r = await del(id);
        expect([r.status, r.code], [409, 'not_an_expense'], reason: 'id=$id $r');
        expect((await row(id)).deletedAt, isNull);
      }
      expect(await balance(), closeTo(opening, 0.001));
    });
  });
}
