// DEFECT-086: re-pairing must lead to counted, authorized desktop recovery.
@Tags(['needs_postgres', 'http_e2e'])
@Timeout(Duration(minutes: 15))
library;

import 'dart:convert';
import 'dart:io' show HttpOverrides;
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' show Value;
import 'package:picpos_erp/data/database/database.dart';
import 'pg_fleet.dart';
import 'http_dsl.dart';

import '../helpers/shift_drawer_fixture.dart';

void main() {
  PgFleet.bindEnvironment();
  late PgFleet fleet;
  final peers = <LanDevice>[];
  Future<LanDevice> pair(
    String id,
    String kind,
    String username,
    String password,
  ) async {
    final peer = LanDevice(fleet.main.overHttp(fleet.base), id);
    peers.add(peer);
    final offer = await fleet.main.issue(kind: kind, branchId: fleet.branch1);
    expect(
      (await peer.pair(offer.code, kind: kind, branchId: fleet.branch1)).status,
      200,
    );
    expect((await peer.login(username, password)).status, 200);
    return peer;
  }

  Future<ApiResp> post(
    LanDevice peer,
    String path,
    Map<String, Object?> body,
    String key,
  ) => fleet.main.overHttp(fleet.base)('POST', path, {
    ...peer.headers(),
    'x-idempotency-key': key,
  }, jsonEncode(body));

  setUp(() async {
    HttpOverrides.global = null;
    peers.clear();
    fleet = await PgFleet.startMain(shim: false);
    await giveTill(fleet.serverDb, fleet.userIds['cashier']!);
  });
  tearDown(() async {
    for (final peer in peers) {
      await peer.dispose();
    }
    await fleet.dispose();
  });

  for (final actual in [5.125, 15.125]) {
    test(
      'DEFECT-086 re-pair, force close counted $actual, release claim and reopen',
      () async {
        final stamp = DateTime.now().microsecondsSinceEpoch;
        final old = await pair('old-$stamp', 'pos', 'cashier', kCashPw);
        final gid = 'repair-$stamp';
        final opened = await post(old, '/api/m1/pos/shifts/open', {
          'globalId': gid,
          'openingBalance': 0,
        }, 'open-$stamp');
        expect(opened.status, 201, reason: '$opened');
        await fleet.serverDb.createSafeTransaction(
          SafeTransactionsCompanion.insert(
            voucherNumber: 'REPAIR-$stamp',
            safeId: fleet.cashSafeId,
            transactionType: 'receipt',
            category: 'receipt',
            amount: 10.125,
            balanceAfter: 10.125,
            userId: Value(fleet.userIds['cashier']),
          ),
        );
        final fresh = await pair('new-$stamp', 'pos', 'cashier', kCashPw);
        final blockedOpen = await post(fresh, '/api/m1/pos/shifts/open', {
          'globalId': 'blocked-$stamp',
          'openingBalance': 0,
        }, 'blocked-$stamp');
        expect(blockedOpen.status, 409);
        final current = await fresh.get('/api/m1/pos/shifts/current');
        expect(current.status, 200);
        expect(current.json['shift'], isNull);
        expect(
          current.json['recoveryState'],
          'previous_device',
          reason: 'DEFECT-086 must not masquerade as no open shift',
        );
        final row = (await fleet.rows(
          "SELECT id FROM shifts WHERE global_id='$gid'",
        )).single;
        final shiftId = row['id'];
        expect(
          await fleet.count(
            'm1_pos_shift_open_claims',
            "shift_global_id='$gid'",
          ),
          1,
        );
        final recoverableStatus = actual < 10.125
            ? 'closing'
            : 'needs_reconciliation';
        await fleet.serverDb.customStatement(
          'UPDATE shifts SET status = ? WHERE id = ?',
          [recoverableStatus, shiftId],
        );
        expect(
          (await fleet.serverDb.getOpenShiftsForBranch(
            branchId: fleet.branch1,
          )).map((s) => s.id),
          contains(shiftId),
        );
        final body = {
          'shiftId': shiftId,
          'actualCash': actual,
          'reason': 'Re-paired phone; drawer counted',
        };
        final cashierDenied = await post(
          fresh,
          '/api/shifts/force-close',
          body,
          'denied-$stamp',
        );
        expect(cashierDenied.status, 403, reason: '$cashierDenied');
        final bypass = await post(
          fresh,
          '/api/shifts/close',
          body,
          'bypass-$stamp',
        );
        expect(
          bypass.status,
          403,
          reason:
              'ordinary close must not bypass recovery requirements: $bypass',
        );
        final manager = await pair(
          'manager-$stamp',
          'client',
          'manager',
          kMgrPw,
        );
        for (final invalid in [
          {'shiftId': shiftId, 'reason': 'count missing'},
          {'shiftId': shiftId, 'actualCash': actual, 'reason': '  '},
        ]) {
          final refused = await post(
            manager,
            '/api/shifts/force-close',
            invalid,
            'invalid-$stamp',
          );
          expect(refused.status, 422, reason: '$refused');
        }
        await fleet.serverDb.setUserBranchAccess(fleet.userIds['manager']!, []);
        final wrongBranch = await post(
          manager,
          '/api/shifts/force-close',
          body,
          'scope-$stamp',
        );
        expect(wrongBranch.status, 403, reason: '$wrongBranch');
        await fleet.serverDb.setUserBranchAccess(fleet.userIds['manager']!, [
          fleet.branch1,
        ]);
        final closed = await post(
          manager,
          '/api/shifts/force-close',
          body,
          'close-$stamp',
        );
        expect(closed.status, 200, reason: '$closed');
        final stored = (await fleet.rows(
          'SELECT * FROM shifts WHERE id=$shiftId',
        )).single;
        expect(stored['status'], 'closed');
        expect(
          (stored['variance'] as num).toDouble(),
          closeTo(actual - 10.125, .0001),
        );
        expect(
          await fleet.count(
            'm1_pos_shift_open_claims',
            "shift_global_id='$gid'",
          ),
          0,
        );
        expect(
          await fleet.num1(
            "SELECT revoked FROM lan_paired_devices WHERE device_id='old-$stamp'",
          ),
          1,
        );
        expect((await old.get('/api/m1/pos/shifts/current')).status, 401);
        final entries = await fleet.rows(
          "SELECT * FROM journal_entries WHERE reference_type='shift_close' AND reference_id=$shiftId",
        );
        expect(entries, hasLength(1));
        final entryId = entries.single['id'];
        final safe = await (fleet.serverDb.select(
          fleet.serverDb.safes,
        )..where((s) => s.id.equals(fleet.cashSafeId))).getSingle();
        final cashAccount = await fleet.serverDb.resolveSafeGlAccount(safe);
        expect(cashAccount, isNotNull);
        final cashLine = (await fleet.rows(
          'SELECT debit, credit FROM journal_entry_lines WHERE entry_id=$entryId AND account_id=${cashAccount!.id}',
        )).single;
        expect((cashLine['debit'] as num).toDouble(), actual > 10.125 ? 5 : 0);
        expect((cashLine['credit'] as num).toDouble(), actual < 10.125 ? 5 : 0);
        expect(
          await fleet.num1(
            'SELECT SUM(debit) FROM journal_entry_lines WHERE entry_id=$entryId',
          ),
          closeTo(5, .0001),
        );
        expect(
          await fleet.num1(
            'SELECT SUM(credit) FROM journal_entry_lines WHERE entry_id=$entryId',
          ),
          closeTo(5, .0001),
        );
        final audit = await fleet.rows(
          "SELECT * FROM activity_logs WHERE action='shift_force_close' AND entity_id=$shiftId",
        );
        expect(audit, hasLength(1));
        expect(audit.single['user_id'], fleet.userIds['manager']);
        expect(
          '${audit.single['description']}',
          contains('${fleet.userIds['cashier']}'),
        );
        // No central handover safe is configured: the existing close retains counted cash.
        expect(
          await fleet.num1(
            'SELECT balance FROM safes WHERE id=${fleet.cashSafeId}',
          ),
          closeTo(actual, .0001),
        );
        final movement = (await fleet.rows(
          "SELECT * FROM safe_transactions WHERE reference_type='shift_close' AND reference_id=$shiftId AND category='shift_variance'",
        )).single;
        expect(movement['user_id'], fleet.userIds['cashier']);
        expect((movement['amount'] as num).toDouble(), closeTo(5, .0001));
        expect(
          movement['transaction_type'],
          actual < 10.125 ? 'payment' : 'receipt',
        );
        final retry = await post(
          manager,
          '/api/shifts/force-close',
          body,
          'retry-$stamp',
        );
        expect(retry.status, 200);
        expect(
          await fleet.count(
            'journal_entries',
            "reference_type='shift_close' AND reference_id=$shiftId",
          ),
          1,
        );
        await fleet.serverDb.customStatement(
          'INSERT INTO m1_pos_shift_open_claims(actor_user_id, branch_id, shift_global_id, terminal_id, device_id, claimed_at) VALUES (?, ?, ?, ?, ?, ?)',
          [fleet.userIds['cashier'], fleet.branch1, gid, old.id, old.id, 1],
        );
        final legacyRetry = await post(manager, '/api/shifts/close', {
          'shiftGlobalId': gid,
          'actualCash': 999,
        }, 'legacy-$stamp');
        expect(legacyRetry.status, 200, reason: '$legacyRetry');
        expect(legacyRetry.json['alreadyClosed'], isTrue);
        expect(
          await fleet.count(
            'm1_pos_shift_open_claims',
            "shift_global_id='$gid'",
          ),
          0,
        );
        final stillClosed = (await fleet.rows(
          'SELECT actual_cash FROM shifts WHERE id=$shiftId',
        )).single;
        expect((stillClosed['actual_cash'] as num).toDouble(), actual);
        expect(
          (await fresh.get('/api/m1/pos/shifts/current')).json['recoveryState'],
          isNot('previous_device'),
        );
        final reopened = await post(fresh, '/api/m1/pos/shifts/open', {
          'globalId': 'after-$stamp',
          'openingBalance': 0,
        }, 'after-$stamp');
        expect(reopened.status, 201, reason: '$reopened');
        final nextId = (await fleet.rows(
          "SELECT id FROM shifts WHERE global_id='after-$stamp'",
        )).single['id'];
        await fleet.serverDb.closeShiftWithAudit(nextId as int, 0);
        expect(
          await fleet.count(
            'm1_pos_shift_open_claims',
            "shift_global_id='after-$stamp'",
          ),
          0,
          reason: 'every non-M1 close releases its claim',
        );
      },
    );
  }
}
