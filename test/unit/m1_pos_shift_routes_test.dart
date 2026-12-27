import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:drift/drift.dart' show Value;
import '../helpers/lan_host_harness.dart';
import '../helpers/shift_drawer_fixture.dart';

void main() {
  late LanHost host;
  late HostFixture fixture;
  late LanDevice pos;
  late int branch;

  setUp(() async {
    host = await LanHost.start();
    fixture = await HostFixture.seed(host.db);
    branch = fixture.branch1;
    await (host.db.update(host.db.branches)..where((b) => b.id.equals(branch)))
        .write(const BranchesCompanion(code: Value('B1')));
    await host.db.setUserBranchAccess(fixture.outsiderId, [branch]);
    await (host.db.update(host.db.users)
          ..where((u) => u.id.equals(fixture.outsiderId)))
        .write(const UsersCompanion(forcePasswordChange: Value(false)));
    final permissions = await host.db.getAllPermissions();
    await host.db.setRolePermissions(
      fixture.mgrRoleId,
      permissions
          .where(
            (p) => {
              PermissionCodes.posAccess,
              PermissionCodes.posShiftOpen,
              PermissionCodes.posShiftClose,
              PermissionCodes.salesCreate,
            }.contains(p.code),
          )
          .map((p) => p.id)
          .toList(),
    );
    await giveTill(host.db, fixture.mgrId);
    pos = LanDevice(
      host.overHttp(await host.serve()),
      'shift-route-pos-${DateTime.now().microsecondsSinceEpoch}',
      rolesFrom: host.db,
    );
    final offer = await host.issue(kind: 'pos', branchId: branch);
    final paired = await pos.pair(offer.code, kind: 'pos', branchId: branch);
    expect(paired.status, 200, reason: '$paired');
    final loggedIn = await pos.login('mgr1', HostFixture.mgrPw);
    expect(loggedIn.status, 200, reason: '$loggedIn');
  });

  tearDown(() async {
    await pos.dispose();
    await host.close();
  });

  test(
    'DEFECT-086 already-closed desktop retry releases a legacy M1 claim',
    () async {
      final gid = 'legacy-closed-${DateTime.now().microsecondsSinceEpoch}';
      final opened = await host.direct(
        'POST',
        '/api/m1/pos/shifts/open',
        {...pos.headers(), 'x-idempotency-key': 'open-$gid'},
        jsonEncode({'globalId': gid, 'openingBalance': 0}),
      );
      expect(opened.status, 201, reason: '$opened');
      final shift = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.globalId.equals(gid))).getSingle();
      await host.db.closeShiftWithAudit(shift.id, 0);
      // Simulate a pre-upgrade desktop close which left its claim behind.
      await host.db.customStatement(
        'INSERT INTO m1_pos_shift_open_claims(actor_user_id, branch_id, shift_global_id, terminal_id, device_id, claimed_at) VALUES (?, ?, ?, ?, ?, ?)',
        [shift.userId, branch, gid, pos.id, pos.id, 1],
      );
      final retried = await host.direct(
        'POST',
        '/api/shifts/close',
        pos.headers(),
        jsonEncode({'shiftGlobalId': gid, 'actualCash': 999}),
      );
      expect(retried.status, 200, reason: '$retried');
      expect(retried.json['alreadyClosed'], isTrue);
      final claims = await host.db
          .customSelect('SELECT * FROM m1_pos_shift_open_claims')
          .get();
      expect(
        claims,
        isEmpty,
        reason: 'an idempotent close must release stale claims too',
      );
      final unchanged = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.id.equals(shift.id))).getSingle();
      expect(
        unchanged.actualCash,
        0,
        reason: 'retry must not re-settle the closed shift',
      );
    },
  );

  test('LOCK-1 no drawer: refused by code, and the same request passes once '
      'the manager assigns one', () async {
    final till = (await host.db.userCashDrawer(fixture.mgrId))!.id;
    await host.db.mirrorCashDrawerOwner(till, null);
    Future<ApiResp> open() => host.direct(
          'POST',
          '/api/m1/pos/shifts/open',
          {...pos.headers(), 'x-idempotency-key': 'lock1-open'},
          jsonEncode({'globalId': 'lock1-shift', 'openingBalance': 0}),
        );
    final refused = await open();
    expect(refused.status, 422, reason: '$refused');
    expect(refused.json['error'], 'cash_drawer_required');
    expect(refused.json['message'], kShiftDrawerMissingMessage);
    expect(await host.db.select(host.db.shifts).get(), isEmpty);

    await host.db.createUserCashDrawer(userId: fixture.mgrId, actorUserId: 1);
    final opened = await open();
    expect(opened.status, 201, reason: '$opened');
    // An open shift outlives its drawer: the phone hears about the shift.
    final own = (await host.db.userCashDrawer(fixture.mgrId))!.id;
    await host.db.mirrorCashDrawerOwner(own, null);
    final second = await host.direct(
      'POST',
      '/api/m1/pos/shifts/open',
      {...pos.headers(), 'x-idempotency-key': 'lock1-again'},
      jsonEncode({'globalId': 'lock1-shift-2', 'openingBalance': 0}),
    );
    expect(second.json['error'], 'shift_already_open');
  });

  test('current and unknown lookup are scoped M1 responses', () async {
    final current = await pos.get('/api/m1/pos/shifts/current');
    expect(current.status, 200);
    expect(current.json['shift'], isNull);
    final missing = await pos.get(
      '/api/m1/pos/shifts/lookup?shiftGlobalId=missing-shift',
    );
    expect(missing.status, 404);
    expect(missing.json['error'], 'shift_not_found');
  });

  test('open ignores client actor identities and is idempotent', () async {
    final gid = 'm1-shift-route-${DateTime.now().microsecondsSinceEpoch}';
    final request = {
      'globalId': gid,
      'openingBalance': 10,
      'userId': 999999,
      'branchId': 999999,
      'terminalId': 999999,
    };
    final openKey = 'shift-open-${DateTime.now().microsecondsSinceEpoch}';
    final first = await host.direct('POST', '/api/m1/pos/shifts/open', {
      ...pos.headers(),
      'x-idempotency-key': openKey,
    }, jsonEncode(request));
    expect(first.status, 201, reason: '$first');
    expect(first.json['shiftGlobalId'], gid);
    final replay = await host.direct('POST', '/api/m1/pos/shifts/open', {
      ...pos.headers(),
      'x-idempotency-key': openKey,
    }, jsonEncode(request));
    expect(replay.status, 201, reason: '$replay');
    expect(replay.json, first.json);
    final conflict = await host.direct(
      'POST',
      '/api/m1/pos/shifts/open',
      {...pos.headers(), 'x-idempotency-key': openKey},
      jsonEncode({...request, 'openingBalance': 11}),
    );
    expect(conflict.status, 409);

    final current = await pos.get('/api/m1/pos/shifts/current');
    expect(current.status, 200);
    final currentShift = Map<String, dynamic>.from(
      current.json['shift'] as Map,
    );
    expect(currentShift['globalId'], gid);
    expect(currentShift['shiftNumber'], isA<int>());
    expect(currentShift['salesCount'], isA<int>());
    expect(currentShift['totalSales'], isA<num>());
    expect(currentShift, isNot(contains('expectedCash')));
    final otherTerminal = LanDevice(
      host.overHttp(await host.serve()),
      'shift-other-terminal-${DateTime.now().microsecondsSinceEpoch}',
      rolesFrom: host.db,
    );
    try {
      final terminalOffer = await host.issue(kind: 'pos', branchId: branch);
      final terminalPair = await otherTerminal.pair(
        terminalOffer.code,
        kind: 'pos',
        branchId: branch,
      );
      expect(terminalPair.status, 200, reason: '$terminalPair');
      final terminalLogin = await otherTerminal.login(
        'mgr1',
        HostFixture.mgrPw,
      );
      expect(terminalLogin.status, 200, reason: '$terminalLogin');
      final otherCurrent = await otherTerminal.get(
        '/api/m1/pos/shifts/current',
      );
      expect(otherCurrent.status, 200);
      expect(otherCurrent.json['shift'], isNull);
      final wrongTerminalClose = await host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {
          ...otherTerminal.headers(),
          'x-idempotency-key': 'wrong-terminal-close',
        },
        jsonEncode({'shiftGlobalId': gid, 'actualCash': 10}),
      );
      expect(wrongTerminalClose.status, 403);
    } finally {
      await otherTerminal.dispose();
    }
    final closeKey = 'shift-close-${DateTime.now().microsecondsSinceEpoch}';
    final closeBody = {
      'shiftGlobalId': gid,
      'actualCash': 10,
      'userId': 999999,
      'branchId': 999999,
      'closingSnapshot': '{"forged":true}',
    };
    final closed = await host.direct('POST', '/api/m1/pos/shifts/close', {
      ...pos.headers(),
      'x-idempotency-key': closeKey,
    }, jsonEncode(closeBody));
    expect(closed.status, 200, reason: '$closed');
    expect(closed.json['status'], 'closed');
    expect(closed.json['closingSnapshot'], isNot('{"forged":true}'));
    final closeReplay = await host.direct('POST', '/api/m1/pos/shifts/close', {
      ...pos.headers(),
      'x-idempotency-key': closeKey,
    }, jsonEncode(closeBody));
    expect(closeReplay.status, 200);
    expect(closeReplay.json, closed.json);
    final closeConflict = await host.direct(
      'POST',
      '/api/m1/pos/shifts/close',
      {...pos.headers(), 'x-idempotency-key': closeKey},
      jsonEncode({...closeBody, 'actualCash': 99}),
    );
    expect(closeConflict.status, 409);
    final queuedSaleReplay = await pos.post('/api/m1/pos/sales', {
      'globalId': 'queued-for-closed-shift',
      'shiftGlobalId': gid,
      'items': const [],
    });
    expect(queuedSaleReplay.status, 409);
    expect(
      queuedSaleReplay.json['error'],
      'shift_closed_manual_reconciliation',
    );
  });

  test(
    'variance is stored and threshold requires a reason, never blocks close otherwise',
    () async {
      await host.db.setSetting('pos_shift_variance_threshold', '1.00');
      final gid = 'variance-shift-${DateTime.now().microsecondsSinceEpoch}';
      final opened = await host.direct(
        'POST',
        '/api/m1/pos/shifts/open',
        {...pos.headers(), 'x-idempotency-key': 'open-$gid'},
        jsonEncode({'globalId': gid, 'openingBalance': 0}),
      );
      expect(opened.status, 201, reason: '$opened');
      final closeKey = 'close-$gid';
      final closeBody = {'shiftGlobalId': gid, 'actualCash': 5};
      final missingReason = await host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {...pos.headers(), 'x-idempotency-key': closeKey},
        jsonEncode(closeBody),
      );
      expect(missingReason.status, 422);
      expect(missingReason.json['error'], 'variance_reason_required');
      final closed = await host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {...pos.headers(), 'x-idempotency-key': closeKey},
        jsonEncode({...closeBody, 'reason': 'drawer recount variance'}),
      );
      expect(closed.status, 200, reason: '$closed');
      final row = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.globalId.equals(gid))).getSingle();
      expect(row.variance, 5);
      expect(row.notes, contains('drawer recount variance'));
    },
  );

  test(
    'shift lookup grants full reports only to owner or reports_shifts actors',
    () async {
      final gid = 'manager-report-${DateTime.now().microsecondsSinceEpoch}';
      final opened = await host.direct(
        'POST',
        '/api/m1/pos/shifts/open',
        {...pos.headers(), 'x-idempotency-key': 'open-$gid'},
        jsonEncode({'globalId': gid, 'openingBalance': 0}),
      );
      expect(opened.status, 201, reason: '$opened');
      final closed = await host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {...pos.headers(), 'x-idempotency-key': 'close-$gid'},
        jsonEncode({'shiftGlobalId': gid, 'actualCash': 0}),
      );
      expect(closed.status, 200, reason: '$closed');

      final permissions = await host.db.getAllPermissions();
      final cashierRole = (await (host.db.select(
        host.db.roles,
      )..where((r) => r.name.equals('موظف فرع (test)'))).getSingle()).id;
      final viewer = LanDevice(
        host.overHttp(await host.serve()),
        'shift-report-viewer-${DateTime.now().microsecondsSinceEpoch}',
        rolesFrom: host.db,
      );
      try {
        await host.db.setRolePermissions(
          cashierRole,
          permissions
              .where((p) => p.code == PermissionCodes.posAccess)
              .map((p) => p.id)
              .toList(),
        );
        final offer = await host.issue(kind: 'pos', branchId: branch);
        final paired = await viewer.pair(
          offer.code,
          kind: 'pos',
          branchId: branch,
        );
        expect(paired.status, 200, reason: '$paired');
        final login = await viewer.login('outsider', HostFixture.outsiderPw);
        expect(login.status, 200, reason: '$login');
        final denied = await viewer.get(
          '/api/m1/pos/shifts/lookup?shiftGlobalId=$gid',
        );
        expect(denied.status, 404);

        await host.db.setRolePermissions(
          cashierRole,
          permissions
              .where(
                (p) => {
                  PermissionCodes.posAccess,
                  PermissionCodes.reportsShifts,
                }.contains(p.code),
              )
              .map((p) => p.id)
              .toList(),
        );
        final allowed = await viewer.get(
          '/api/m1/pos/shifts/lookup?shiftGlobalId=$gid',
        );
        expect(allowed.status, 200, reason: '$allowed');
        final report = Map<String, dynamic>.from(allowed.json['shift'] as Map);
        expect(report['status'], 'closed');
        expect(report['closingSnapshot'], isNotNull);
      } finally {
        await viewer.dispose();
      }
    },
  );

  test(
    'shift open and close permissions are independent from pos_access',
    () async {
      final permissions = await host.db.getAllPermissions();
      final cashierRole = (await (host.db.select(
        host.db.roles,
      )..where((r) => r.name.equals('موظف فرع (test)'))).getSingle()).id;
      await host.db.setRolePermissions(
        cashierRole,
        permissions
            .where((p) => p.code == PermissionCodes.posAccess)
            .map((p) => p.id)
            .toList(),
      );
      final viewer = LanDevice(
        host.overHttp(await host.serve()),
        'shift-viewer-${DateTime.now().microsecondsSinceEpoch}',
        rolesFrom: host.db,
      );
      try {
        final offer = await host.issue(kind: 'pos', branchId: branch);
        final paired = await viewer.pair(
          offer.code,
          kind: 'pos',
          branchId: branch,
        );
        expect(paired.status, 200, reason: '$paired');
        final login = await viewer.login('outsider', HostFixture.outsiderPw);
        expect(login.status, 200, reason: '$login');
        final denied = await viewer.post('/api/m1/pos/shifts/open', {
          'globalId': 'permission-denied-shift',
          'openingBalance': 0,
        });
        expect(denied.status, 403);
      } finally {
        await viewer.dispose();
      }
    },
  );
}
