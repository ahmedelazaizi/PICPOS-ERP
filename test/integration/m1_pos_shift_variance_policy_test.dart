import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/api/api_handler.dart'
    show debugM1PosShiftFailPhase;
import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late LanHost host;
  late HostFixture fixture;
  late LanDevice pos;
  var serial = 0;

  setUp(() async {
    ApprovalProofStore.resetForTesting();
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    await (host.db.update(host.db.branches)
          ..where((b) => b.id.equals(fixture.branch1)))
        .write(const BranchesCompanion(code: Value('B1')));
    final permissions = await host.db.getAllPermissions();
    await host.db.setRolePermissions(
      fixture.mgrRoleId,
      permissions
          .where(
            (p) => {
              'pos_access',
              'pos_shift_open',
              'pos_shift_close',
            }.contains(p.code),
          )
          .map((p) => p.id)
          .toList(),
    );
    await giveTill(host.db, fixture.mgrId);
    pos = LanDevice(host.direct, 'variance-policy-pos', rolesFrom: host.db);
    final offer = await host.issue(kind: 'pos', branchId: fixture.branch1);
    expect(
      (await pos.pair(
        offer.code,
        kind: 'pos',
        branchId: fixture.branch1,
      )).status,
      200,
    );
    expect((await pos.login('mgr1', HostFixture.mgrPw)).status, 200);
  });
  tearDown(() async {
    await pos.dispose();
    await host.close();
  });

  Future<ApiResp> close(
    String gid,
    double amount, {
    String? reason,
    String? proof,
    String? key,
  }) => host.direct(
    'POST',
    '/api/m1/pos/shifts/close',
    {...pos.headers(), 'x-idempotency-key': key ?? 'close-${serial++}'},
    jsonEncode({
      'shiftGlobalId': gid,
      'actualCash': amount,
      if (reason != null) 'reason': reason,
      if (proof != null) 'approvalProof': proof,
    }),
  );

  Future<String> open() async {
    final gid = 'policy-shift-${serial++}';
    final response = await host.direct(
      'POST',
      '/api/m1/pos/shifts/open',
      {...pos.headers(), 'x-idempotency-key': 'open-$gid'},
      jsonEncode({'globalId': gid, 'openingBalance': 1000}),
    );
    expect(response.status, 201, reason: '$response');
    return gid;
  }

  for (final scenario in [
    (
      name: 'default below 20',
      setting: null,
      legacy: null,
      actual: 985.0,
      status: 200,
    ),
    (
      name: 'default above 20',
      setting: null,
      legacy: null,
      actual: 975.0,
      status: 422,
    ),
    (
      name: 'index 2 permits 50',
      setting: '2',
      legacy: null,
      actual: 950.0,
      status: 200,
    ),
    (
      name: 'index 2 requires above 50',
      setting: '2',
      legacy: null,
      actual: 949.0,
      status: 422,
    ),
    (
      name: 'index 3 unlimited',
      setting: '3',
      legacy: '5',
      actual: 0.0,
      status: 200,
    ),
    (
      name: 'legacy amount fallback',
      setting: null,
      legacy: '10',
      actual: 985.0,
      status: 422,
    ),
    (
      name: 'new key wins',
      setting: '1',
      legacy: '5',
      actual: 985.0,
      status: 200,
    ),
    (
      name: 'invalid new key defaults',
      setting: '50',
      legacy: '100',
      actual: 975.0,
      status: 422,
    ),
  ]) {
    test('reason policy: ${scenario.name}', () async {
      if (scenario.setting != null)
        await host.db.setSetting('pos_shift_diff_threshold', scenario.setting!);
      if (scenario.legacy != null)
        await host.db.setSetting(
          'pos_shift_variance_threshold',
          scenario.legacy!,
        );
      final gid = await open();
      final response = await close(gid, scenario.actual);
      expect(response.status, scenario.status, reason: '$response');
      final shift = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.globalId.equals(gid))).getSingle();
      if (scenario.status == 422) {
        expect(response.json['error'], 'variance_reason_required');
        expect(shift.status, 'open');
      } else {
        expect(shift.status, 'closed');
        expect(shift.variance, scenario.actual - 1000);
      }
    });
  }

  test(
    'critical approval follows reason and authenticates manager; receipt, audit and JE name both users',
    () async {
      await host.db.setSetting('pos_shift_critical_threshold', '1');
      final gid = await open();
      expect((await close(gid, 700)).json['error'], 'variance_reason_required');
      final required = await close(gid, 700, reason: 'recount');
      expect(required.status, 422);
      expect(required.json['error'], 'variance_approval_required');
      expect(required.json['criticalLimit'], 100);
      expect(required.json['variance'], 300);
      final grant = await host.direct(
        'POST',
        '/api/approvals/grant',
        pos.headers(),
        jsonEncode({
          'permission': 'approve_high_value_return',
          'scope': 'shift_variance',
          'username': 'admin',
          'password': kHostAdminPw,
        }),
      );
      expect(grant.status, 200, reason: '$grant');
      final proof = grant.json['proof'] as String;
      final response = await close(
        gid,
        700,
        reason: 'recount',
        proof: proof,
        key: 'approved-close',
      );
      expect(response.status, 200, reason: '$response');
      expect(
        response.json['notes'],
        contains('اعتمد الفرق: ${grant.json['approverName']}'),
      );
      final shift = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.globalId.equals(gid))).getSingle();
      final logs = await (host.db.select(
        host.db.activityLogs,
      )..where((l) => l.action.equals('shift_variance_approved'))).get();
      expect(logs, hasLength(1));
      expect(logs.single.description, contains('Manager'));
      expect(
        logs.single.description,
        contains(grant.json['approverName'] as String),
      );
      final journals =
          await (host.db.select(host.db.journalEntries)..where(
                (j) =>
                    j.referenceType.equals('shift_close') &
                    j.referenceId.equals(shift.id),
              ))
              .get();
      expect(journals, hasLength(1));
      expect(journals.single.description, contains('أغلقها: Manager'));
      expect(
        journals.single.description,
        contains('اعتمد الفرق: ${grant.json['approverName']}'),
      );
      expect(
        (await close(
          gid,
          700,
          reason: 'recount',
          proof: proof,
          key: 'approved-close',
        )).json,
        response.json,
      );
      expect(
        (await close(
          gid,
          701,
          reason: 'recount',
          proof: proof,
          key: 'approved-close',
        )).status,
        409,
      );
      final next = await open();
      final reused = await close(next, 700, reason: 'recount', proof: proof);
      expect(reused.status, 422);
      expect(reused.json['code'], 'approval_already_used');
    },
  );

  test(
    'interrupted approved close resumes with same proof and one approval audit',
    () async {
      await host.db.setSetting('pos_shift_critical_threshold', '1');
      final gid = await open();
      final proof = ApprovalProof.mint(
        permission: 'approve_high_value_return',
        requesterId: fixture.mgrId,
        approverId: 1,
        deviceId: 'variance-policy-pos',
        scope: 'shift_variance',
      )!;
      debugM1PosShiftFailPhase = 'variance_je';
      try {
        final interrupted = await close(
          gid,
          700,
          reason: 'recount',
          proof: proof,
          key: 'recover-approved',
        );
        expect(interrupted.status, 503, reason: '$interrupted');
        final resumed = await close(
          gid,
          700,
          reason: 'recount',
          proof: proof,
          key: 'recover-approved',
        );
        expect(resumed.status, 200, reason: '$resumed');
        expect(resumed.json['notes'], contains('اعتمد الفرق:'));
        final logs = await (host.db.select(
          host.db.activityLogs,
        )..where((l) => l.action.equals('shift_variance_approved'))).get();
        expect(logs, hasLength(1));
        expect(logs.single.description, contains('Manager'));
        final entries = await (host.db.select(
          host.db.journalEntries,
        )..where((j) => j.referenceType.equals('shift_close'))).get();
        expect(entries, hasLength(1));
        expect(entries.single.description, contains('أغلقها: Manager'));
        expect(entries.single.description, contains('اعتمد الفرق:'));
      } finally {
        debugM1PosShiftFailPhase = null;
      }
    },
  );

  for (final scenario in ['self', 'unauthorised', 'wrong scope', 'expired']) {
    test('critical variance refuses $scenario proof without closing', () async {
      await host.db.setSetting('pos_shift_critical_threshold', '1');
      final gid = await open();
      if (scenario == 'self') {
        final permissions = await host.db.getAllPermissions();
        await host.db.setRolePermissions(
          fixture.mgrRoleId,
          permissions
              .where(
                (p) => {
                  'pos_access',
                  'pos_shift_open',
                  'pos_shift_close',
                  'approve_high_value_return',
                }.contains(p.code),
              )
              .map((p) => p.id)
              .toList(),
        );
      }
      final proof = ApprovalProof.mint(
        permission: 'approve_high_value_return',
        requesterId: fixture.mgrId,
        approverId: scenario == 'self'
            ? fixture.mgrId
            : scenario == 'unauthorised'
            ? fixture.outsiderId
            : 1,
        deviceId: 'variance-policy-pos',
        scope: scenario == 'wrong scope' ? 'returns' : 'shift_variance',
        nowMs: scenario == 'expired'
            ? DateTime.now()
                  .subtract(const Duration(minutes: 6))
                  .millisecondsSinceEpoch
            : null,
      )!;
      final response = await close(gid, 700, reason: 'recount', proof: proof);
      expect(response.status, 422, reason: '$response');
      expect(response.json['error'], 'variance_approval_required');
      final shift = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.globalId.equals(gid))).getSingle();
      expect(shift.status, 'open');
      expect(
        await (host.db.select(
          host.db.activityLogs,
        )..where((l) => l.action.equals('shift_variance_approved'))).get(),
        isEmpty,
      );
    });
  }

  test(
    'cash is governing: unsubmitted channel counts are ignored and unset critical does not require proof',
    () async {
      final gid = await open();
      final response = await host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {...pos.headers(), 'x-idempotency-key': 'cash-only'},
        jsonEncode({
          'shiftGlobalId': gid,
          'actualCash': 700,
          'actualCard': 9999,
          'actualClick': 9999,
          'reason': 'recount',
        }),
      );
      expect(response.status, 200, reason: '$response');
      final snapshot =
          jsonDecode(response.json['closingSnapshot'] as String) as Map;
      expect(snapshot['actualCard'], 0);
      expect(snapshot['actualClick'], 0);
      expect(response.json['variance'], -300);
    },
  );
}
