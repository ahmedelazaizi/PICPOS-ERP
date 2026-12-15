// S6: adversarial tests for the desktop side of the admin command chain
// (review I2, I4, M3, M11 and the S6 list): a malicious cloud injects,
// forges, floods and replays; a crash lands mid-command; the app restarts.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/warehouse_permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_alerts.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';
import 'package:picpos_erp/services/admin_commands/admin_pair_bind_store.dart';

import 'support/signed_admin_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SignedAdminHarness phone;
  late AdminCommandExecutor executor;
  late DateTime clock;
  late int officerId;
  const userGid = 's6-approver';
  const approverName = 'S6 Approver Display';

  Future<void> grant(int roleId, String code) async {
    final existing = await (db.select(db.permissions)..where((p) => p.code.equals(code))).getSingleOrNull();
    final permissionId =
        existing?.id ??
        await db.into(db.permissions).insert(PermissionsCompanion.insert(code: code, name: code, category: 'test'));
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(roleId: roleId, permissionId: permissionId));
  }

  Future<int> user(String name, int roleId, {String? gid, String? display}) async {
    final id = await db.createUser(username: name, password: 's6-pw-$name-9X', displayName: display ?? name, roleId: roleId);
    if (gid != null) await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [gid, id]);
    return id;
  }

  Future<int> count(String sql) async => (await db.customSelect(sql).getSingle()).read<int>('n');
  Future<String?> draftStatus(int id) async => (await db.getReturnDraft(id))?.status.name;

  Future<Map<String, dynamic>> reject({String? id, int draft = 1}) => phone.relayItem(
    id: id ?? SignedAdminHarness.idFor('s6-${DateTime.now().microsecondsSinceEpoch}'),
    type: 'reject.sales_return_draft',
    params: {'draftId': '$draft', 'reason': 's6'},
    ev: 0,
    now: clock,
  );

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    clock = DateTime.utc(2026, 11, 17, 10);
    final approverRole = await db.insertRole(name: 's6_approver');
    for (final code in [PermissionCodes.mobileAdminAccess, PermissionCodes.dashboardAccess, PermissionCodes.salesReturnApprove]) {
      await grant(approverRole, code);
    }
    await user('s6_approver', approverRole, gid: userGid, display: approverName);
    await db.setSetting('mobile_admin_user_$userGid', r'pbkdf2$120000$test$hash');
    final officerRole = await db.insertRole(name: 's6_officer');
    await grant(officerRole, WarehousePermissionCodes.devicesPairManage);
    officerId = await user('s6_officer', officerRole);
    await db.ensureReturnDraftsSchema();
    for (final g in ['s6-draft-1', 's6-draft-2']) {
      await db.customStatement(
        "INSERT INTO return_drafts(kind,status,original_invoice_id,branch_id,total,global_id,row_version) "
        "VALUES('sales','draft',9001,NULL,12.5,'$g',0)",
      );
    }
    phone = await SignedAdminHarness.create(userGlobalId: userGid);
    await AdminRemoteCommandsSwitch.setEnabled(db, true); // RC1: off by default; the owner opts in explicitly
    await phone.trust(db, now: () => clock);
    executor = AdminCommandExecutor(db, null, phone.audienceProvider, () => clock);
  });
  tearDown(() => db.close());

  group('I4: audit is atomic with the result', () {
    test('a crash while auditing rolls the whole command back (final execution_failed, id free); a re-sent command then runs and audits once', () async {
      // The audit insert fails -> in the old design the command had already
      // committed with no audit row. Now nothing commits.
      await db.customStatement(
        "CREATE TRIGGER s6_no_audit BEFORE INSERT ON activity_logs WHEN NEW.action = 'remote_command_executed' "
        "BEGIN SELECT RAISE(ABORT, 's6-crash'); END",
      );
      final item = await reject();
      // CON-C: the failed audit used to throw out of `execute` (silent
      // redelivery); it is now a final, audited `execution_failed` refusal.
      final failed = await executor.execute(item);
      expect(failed, {'status': 'rejected', 'reason': CommandRejectCodes.executionFailed});
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'remote_command_rejected'"), 1);
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'remote_command_executed'"), 0);
      expect(await draftStatus(1), ReturnRecordStatus.draft.name, reason: 'effect rolled back with the audit');
      expect(await count('SELECT COUNT(*) AS n FROM remote_commands'), 0, reason: 'ledger rolled back too');

      await db.customStatement('DROP TRIGGER s6_no_audit');
      final retry = await executor.execute(item); // the same bytes, id still free
      expect(retry['status'], 'done', reason: '$retry');
      expect(await draftStatus(1), ReturnRecordStatus.rejected.name);
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'remote_command_executed'"), 1);
    });

    test('the executed row names the verified user', () async {
      await executor.execute(await reject());
      final row = await db.customSelect("SELECT user_name FROM activity_logs WHERE action = 'remote_command_executed'").getSingle();
      expect(row.data['user_name'], approverName);
    });
  });

  group('I4: an unverified uid is never attributed', () {
    test('an injected unsigned item claiming the approver: system row, no name in row or notification', () async {
      final item = await phone.relayItem(
        id: SignedAdminHarness.idFor('claim'),
        type: 'reject.sales_return_draft',
        params: {'draftId': '1', 'reason': 'x'},
        ev: 0,
        now: clock,
        sign: false,
      );
      final result = await executor.execute(item);
      expect(result['reason'], CommandRejectCodes.unsignedCommand);
      final row = await db.customSelect("SELECT user_id, user_name, description FROM activity_logs WHERE action = 'remote_command_rejected'").getSingle();
      expect(row.data['user_id'], isNull);
      expect(row.data['user_name'], 'system');
      expect('${row.data['description']}', contains('ادعاء غير موثَّق'));
      final bodies = await db.customSelect("SELECT body FROM notifications WHERE related_entity_type = 'remote_command'").get();
      expect(bodies, isNotEmpty);
      for (final b in bodies) {
        expect('${b.data['body']}', isNot(contains(approverName)));
      }
    });
  });

  group('I4: what a hostile cloud injects is a security alert', () {
    Future<int> security() => count(
      "SELECT COUNT(*) AS n FROM notifications WHERE type = 'security' AND related_entity_type = 'remote_command' AND user_id = $officerId",
    );
    Future<int> warnings() => count(
      "SELECT COUNT(*) AS n FROM notifications WHERE type = 'warning' AND related_entity_type = 'remote_command' AND user_id = $officerId",
    );

    test('unsigned_command', () async {
      await executor.execute({'id': 'a' * 32, 'envelope': {'x': 1}, 'user': {'globalId': userGid}});
      expect(await security(), 1);
      expect(await warnings(), 0);
    });

    test('malformed_command', () async {
      final r = await executor.execute({'id': 'b' * 32, 'envelope': {'foo': 1}, 'sig': 'ed25519:AAAA'});
      expect(r['reason'], CommandRejectCodes.malformedCommand);
      expect(await security(), 1);
      expect(await warnings(), 0);
    });

    test('device_key_unverified (a device the desktop never confirmed)', () async {
      final stranger = await SignedAdminHarness.create(userGlobalId: userGid, deviceId: 'ghost', phoneSeed: 40, desktopSeed: 3);
      final r = await executor.execute(
        await stranger.relayItem(id: SignedAdminHarness.idFor('g'), type: 'reject.sales_return_draft', params: {'draftId': '1', 'reason': 'x'}, ev: 0, now: clock),
      );
      expect(r['reason'], CommandRejectCodes.deviceKeyUnverified);
      expect(await security(), 1);
      expect(await warnings(), 0);
    });

    test('a flood of 60 forged items from one device raises one alert per officer and one audit row (review N5)', () async {
      for (var i = 0; i < 60; i++) {
        await executor.execute({'id': SignedAdminHarness.idFor('flood$i'), 'envelope': {'did': 'one-device'}, 'user': {'globalId': 'x'}});
      }
      expect(await security(), 1, reason: 'same device + reason inside the window');
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'remote_command_rejected'"), 1);
    });

    test('varying the device id per item cannot exceed the global budget', () async {
      for (var i = 0; i < 40; i++) {
        await executor.execute({'id': SignedAdminHarness.idFor('v$i'), 'envelope': {'did': 'dev$i'}, 'user': {'globalId': 'x'}});
      }
      expect(await security(), AdminCommandAlerts.notifyBudget);
    });

    test('the window passes: a new alert may be raised after an hour', () async {
      await executor.execute({'id': 'c' * 32, 'envelope': {'did': 'd'}});
      clock = clock.add(AdminCommandAlerts.notifyWindow + const Duration(seconds: 1));
      await executor.execute({'id': 'd' * 32, 'envelope': {'did': 'd'}});
      expect(await security(), 2);
    });
  });

  group('M3: a malformed relay item never throws', () {
    test('user is a string, a list or missing → refused, not a crash', () async {
      for (final bad in <Object?>['x', [1], 5, null]) {
        final item = await reject(id: SignedAdminHarness.idFor('bad-user-${jsonEncode(bad)}'));
        item['user'] = bad;
        final r = await executor.execute(item);
        expect(r['status'], 'rejected', reason: '$bad');
        expect(r['reason'], CommandRejectCodes.userMismatch);
      }
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
    });

    test('envelope of the wrong type and a non-string sig are refused', () async {
      for (final item in <Map<String, dynamic>>[
        {'id': 'e' * 32, 'envelope': 'text', 'sig': 'x'},
        {'id': 'f' * 32, 'envelope': <Object?>[], 'sig': 5},
        {'envelope': null},
        <String, dynamic>{},
      ]) {
        final r = await executor.execute(item);
        expect(r['status'], 'rejected', reason: '$item');
      }
    });
  });

  group('S6 scenarios', () {
    test('concurrent duplicate deliveries run the command exactly once', () async {
      final item = await reject();
      final copies = [for (var i = 0; i < 6; i++) jsonDecode(jsonEncode(item)) as Map<String, dynamic>];
      final results = await Future.wait(copies.map(executor.execute));
      expect(results.where((r) => r['status'] == 'done'), isNotEmpty);
      for (final r in results) {
        expect(r, results.first, reason: 'every copy gets the same stored answer');
      }
      expect(await draftStatus(1), ReturnRecordStatus.rejected.name);
      expect(await count('SELECT COUNT(*) AS n FROM remote_commands'), 1);
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'remote_command_executed'"), 1);
    });

    test('a revoked device is refused even with a valid signature, and leaves the ledger clean', () async {
      final item = await reject();
      await AdminDeviceKeys(db, now: () => clock).revokeLocally(phone.deviceId);
      final r = await executor.execute(item);
      expect(r['reason'], CommandRejectCodes.deviceRevoked);
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
    });

    test('an expired command is refused', () async {
      final nowMs = clock.millisecondsSinceEpoch;
      const week = 7 * 24 * 3600 * 1000;
      final exp = nowMs - 2 * 60 * 1000 - 1;
      final item = await phone.relayItem(
        id: SignedAdminHarness.idFor('expired'),
        type: 'reject.sales_return_draft',
        params: {'draftId': '1', 'reason': 'x'},
        ev: 0,
        iat: exp - week,
        exp: exp,
        pinAt: exp - week - 1000,
        now: clock,
      );
      expect((await executor.execute(item))['reason'], CommandRejectCodes.commandExpired);
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
    });

    test('restart: a brand-new executor over the same database replays the stored result without re-running', () async {
      final item = await reject();
      final first = await executor.execute(item);
      expect(first['status'], 'done');
      final afterRestart = AdminCommandExecutor(db, null, phone.audienceProvider, () => clock.add(const Duration(minutes: 3)));
      expect(await afterRestart.execute(jsonDecode(jsonEncode(item)) as Map<String, dynamic>), first);
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'remote_command_executed'"), 1);
    });

    test('restart does not forget a local revocation', () async {
      await AdminDeviceKeys(db, now: () => clock).revokeLocally(phone.deviceId);
      final afterRestart = AdminCommandExecutor(db, null, phone.audienceProvider, () => clock);
      expect((await afterRestart.execute(await reject()))['reason'], CommandRejectCodes.deviceRevoked);
    });
  });

  group('I2: a manual confirmation needs a code this desktop issued for that user', () {
    late AdminDeviceKeys keys;
    late AdminPairBindStore binds;
    late String pub;
    late String fp;
    final secrets = <String, String>{};

    setUp(() async {
      keys = AdminDeviceKeys(db, now: () => clock);
      secrets.clear();
      binds = AdminPairBindStore(readSecret: (k) async => secrets[k], writeSecret: (k, v) async => secrets[k] = v, now: () => clock);
      final signer = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 77 + i));
      pub = await signer.publicKeyBase64();
      fp = await signingKeyFingerprint(pub);
    });

    test('the cloud lists the OWNER for a phone nobody paired for the owner → refused, nothing pinned', () async {
      await binds.issue(code: 'CODE0001', userGlobalId: 'employee-gid'); // the desktop paired an employee
      await expectLater(
        keys.confirmManually(deviceId: 'evil', userGlobalId: 'owner-gid', publicKey: pub, shownFingerprint: fp, binds: binds),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'no_local_pairing_for_user')),
      );
      expect(await keys.get('evil'), isNull);
    });

    test('the user the desktop really issued a code for is accepted', () async {
      await binds.issue(code: 'CODE0002', userGlobalId: 'employee-gid');
      final row = await keys.confirmManually(deviceId: 'ok', userGlobalId: 'employee-gid', publicKey: pub, shownFingerprint: fp, binds: binds);
      expect(row.userGlobalId, 'employee-gid');
      expect(row.isVerified, isTrue);
    });

    test('an expired local code no longer vouches for anyone', () async {
      await binds.issue(code: 'CODE0003', userGlobalId: 'employee-gid');
      clock = clock.add(AdminPairBindStore.ttl + const Duration(minutes: 1));
      await expectLater(
        keys.confirmManually(deviceId: 'late', userGlobalId: 'employee-gid', publicKey: pub, shownFingerprint: fp, binds: binds),
        throwsA(isA<StateError>()),
      );
    });
  });

}
