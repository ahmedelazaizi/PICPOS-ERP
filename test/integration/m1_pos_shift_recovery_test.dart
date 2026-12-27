import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value, Variable;
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart'
    show debugM1PosShiftFailPhase;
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
    final base = await host.serve();
    pos = LanDevice(
      host.overHttp(base),
      'shift-recovery-pos-${DateTime.now().microsecondsSinceEpoch}',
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

  test(
    'failure after settlement is recoverable without duplicate close effects',
    () async {
      final gid = 'recovery-shift-${DateTime.now().microsecondsSinceEpoch}';
      final openKey = 'recovery-open-$gid';
      final opened = await host.direct(
        'POST',
        '/api/m1/pos/shifts/open',
        {...pos.headers(), 'x-idempotency-key': openKey},
        jsonEncode({'globalId': gid, 'openingBalance': 0}),
      );
      expect(opened.status, 201, reason: '$opened');

      final closeKey = 'recovery-close-$gid';
      final closeBody = {
        'shiftGlobalId': gid,
        'actualCash': 5,
        'closingSnapshot': '{"forged":true}',
        'userId': 999999,
        'branchId': 999999,
      };
      debugM1PosShiftFailPhase = 'fiscal_lock';
      final interrupted = await host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {...pos.headers(), 'x-idempotency-key': closeKey},
        jsonEncode(closeBody),
      );
      expect(interrupted.status, 503, reason: '$interrupted');
      expect(interrupted.json['error'], 'shift_needs_reconciliation');

      final currentAfterAmbiguousClose = await pos.get(
        '/api/m1/pos/shifts/current',
      );
      expect(currentAfterAmbiguousClose.status, 200);
      final currentShift = Map<String, dynamic>.from(
        currentAfterAmbiguousClose.json['shift'] as Map,
      );
      expect(currentShift['status'], 'needs_reconciliation');
      expect(currentShift, isNot(contains('expectedCash')));

      final lookupAfterAmbiguousClose = await pos.get(
        '/api/m1/pos/shifts/lookup?shiftGlobalId=$gid',
      );
      expect(lookupAfterAmbiguousClose.status, 200);
      final interruptedShift = Map<String, dynamic>.from(
        lookupAfterAmbiguousClose.json['shift'] as Map,
      );
      expect(interruptedShift['status'], 'needs_reconciliation');
      expect(interruptedShift['expectedCash'], isNull);
      expect(interruptedShift['closingSnapshot'], isNull);
      final shift = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.globalId.equals(gid))).getSingle();
      final effectsBefore = await _closeEffectCounts(host.db, shift.id);

      final recovered = await host.direct('POST', '/api/m1/pos/shifts/close', {
        ...pos.headers(),
        'x-idempotency-key': closeKey,
      }, jsonEncode(closeBody));
      expect(recovered.status, 200, reason: '$recovered');
      expect(recovered.json['status'], 'closed');
      expect(recovered.json['closingSnapshot'], isNot('{"forged":true}'));
      // R5 (DEFECT-019): the interrupted close is now ONE rolled-back
      // transaction, so it left NOTHING behind (before: the variance entry of
      // the interrupted attempt stayed committed and the retry had to skip
      // it). The recovery creates the close effects exactly once — never twice.
      expect(effectsBefore, (0, 0), reason: 'interrupted close rolled back');
      // LOCK-1: the cashier has an own drawer, so the surplus also moves it once.
      expect(await _closeEffectCounts(host.db, shift.id), (1, 1),
          reason: 'recovery posts the variance movement and entry exactly once');

      final finalLookup = await pos.get(
        '/api/m1/pos/shifts/lookup?shiftGlobalId=$gid',
      );
      expect(finalLookup.status, 200);
      final finalShift = Map<String, dynamic>.from(
        finalLookup.json['shift'] as Map,
      );
      expect(finalShift['status'], 'closed');
      expect(finalShift['closingSnapshot'], isNotNull);
    },
  );

  test(
    'failure after DAO close returns the committed close from the same key',
    () async {
      final gid =
          'post-close-recovery-${DateTime.now().microsecondsSinceEpoch}';
      final opened = await host.direct(
        'POST',
        '/api/m1/pos/shifts/open',
        {...pos.headers(), 'x-idempotency-key': 'open-$gid'},
        jsonEncode({'globalId': gid, 'openingBalance': 0}),
      );
      expect(opened.status, 201, reason: '$opened');
      final closeBody = {'shiftGlobalId': gid, 'actualCash': 0};
      final closeKey = 'close-$gid';
      debugM1PosShiftFailPhase = 'after_close_dao';
      final interrupted = await host.direct(
        'POST',
        '/api/m1/pos/shifts/close',
        {...pos.headers(), 'x-idempotency-key': closeKey},
        jsonEncode(closeBody),
      );
      expect(interrupted.status, 503, reason: '$interrupted');
      final shift = await (host.db.select(
        host.db.shifts,
      )..where((s) => s.globalId.equals(gid))).getSingle();
      expect(shift.status, 'closed');
      final effectsBefore = await _closeEffectCounts(host.db, shift.id);

      final recovered = await host.direct('POST', '/api/m1/pos/shifts/close', {
        ...pos.headers(),
        'x-idempotency-key': closeKey,
      }, jsonEncode(closeBody));
      expect(recovered.status, 200, reason: '$recovered');
      expect(recovered.json['status'], 'closed');
      expect(recovered.json['closingSnapshot'], isNotNull);
      expect(await _closeEffectCounts(host.db, shift.id), effectsBefore);
    },
  );

  tearDown(() async {
    debugM1PosShiftFailPhase = null;
    await pos.dispose();
    await host.close();
  });
}

Future<(int, int)> _closeEffectCounts(AppDatabase db, int shiftId) async {
  final safe = await db
      .customSelect(
        "SELECT COUNT(*) AS n FROM safe_transactions WHERE reference_type = 'shift_close' AND reference_id = ? AND category = 'shift_variance'",
        variables: [Variable<int>(shiftId)],
      )
      .getSingle();
  final journal = await db
      .customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'shift_close' AND reference_id = ?",
        variables: [Variable<int>(shiftId)],
      )
      .getSingle();
  return ((safe.data['n'] as num).toInt(), (journal.data['n'] as num).toInt());
}
