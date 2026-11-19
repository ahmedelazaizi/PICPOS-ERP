// S5 (admin_security_plan §5.5, §8): the desktop is the judge of every remote
// command. A hostile cloud (inject / tamper / replay / expire / revoked
// device / wrong key / wrong audience / stale PIN) is refused, leaves no
// effect on the data, and is audited; a good signed command still runs.
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/warehouse_permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_alerts.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_retention.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import 'support/signed_admin_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SignedAdminHarness phone;
  late AdminCommandExecutor executor;
  late DateTime clock;
  late int officerId;
  const userGid = 'm5-approver';

  Future<void> grant(int roleId, String code) async {
    final existing = await (db.select(db.permissions)..where((p) => p.code.equals(code))).getSingleOrNull();
    final permissionId =
        existing?.id ??
        await db
            .into(db.permissions)
            .insert(PermissionsCompanion.insert(code: code, name: code, category: 'test'));
    await db
        .into(db.rolePermissions)
        .insert(RolePermissionsCompanion.insert(roleId: roleId, permissionId: permissionId));
  }

  Future<int> user(String name, int roleId, {String? gid}) async {
    final id = await db.createUser(username: name, password: 'm5-pw-$name-9X', displayName: name, roleId: roleId);
    if (gid != null) await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [gid, id]);
    return id;
  }

  Future<Map<String, dynamic>> reject({
    String? id,
    int draft = 1,
    int version = 0,
    Map<String, Object?>? extra,
    Future<Map<String, dynamic>> Function(Future<Map<String, dynamic>> Function() build)? mutate,
  }) => phone.relayItem(
    id: id ?? SignedAdminHarness.idFor('cmd-${DateTime.now().microsecondsSinceEpoch}'),
    type: 'reject.sales_return_draft',
    params: {'draftId': '$draft', 'reason': 'm5', ...?extra},
    ev: version,
    now: clock,
  );

  Future<String?> draftStatus(int id) async => (await db.getReturnDraft(id))?.status.name;

  Future<int> count(String sql, [List<Object?> args = const []]) async =>
      (await db.customSelect(sql, variables: [for (final a in args) Variable(a)]).getSingle()).read<int>('n');

  Future<int> audits(String action) =>
      count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = '$action'");

  /// Notifications the device officer received (the seeded system admin also
  /// receives them; counted per recipient).
  Future<int> notes(String type) => count(
    "SELECT COUNT(*) AS n FROM notifications WHERE type = '$type' AND related_entity_type = 'remote_command' "
    'AND user_id = $officerId',
  );

  Future<int> ledgerRows() => count('SELECT COUNT(*) AS n FROM remote_commands');

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    clock = DateTime.utc(2026, 11, 17, 10);
    final approverRole = await db.insertRole(name: 'm5_approver');
    for (final code in [
      PermissionCodes.mobileAdminAccess,
      PermissionCodes.dashboardAccess,
      PermissionCodes.salesReturnApprove,
    ]) {
      await grant(approverRole, code);
    }
    await user('m5_approver', approverRole, gid: userGid);
    await db.setSetting('mobile_admin_user_$userGid', r'pbkdf2$120000$test$hash');
    final officerRole = await db.insertRole(name: 'm5_device_officer');
    await grant(officerRole, WarehousePermissionCodes.devicesPairManage);
    officerId = await user('m5_officer', officerRole);
    await db.ensureReturnDraftsSchema();
    for (final g in ['m5-draft-1', 'm5-draft-2']) {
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

  group('a good signed command', () {
    test('runs once, is audited and announced to the device officer', () async {
      final item = await reject();
      final result = await executor.execute(item);
      expect(result['status'], 'done', reason: '$result');
      expect(await draftStatus(1), ReturnRecordStatus.rejected.name);
      expect(await audits(AdminCommandAlerts.auditExecuted), 1);
      final note = await db
          .customSelect('SELECT title, body, type, user_id FROM notifications WHERE related_entity_type = ? AND user_id = ?',
              variables: [const Variable('remote_command'), Variable(officerId)])
          .getSingle();
      expect(note.data['user_id'], officerId);
      expect(note.data['type'], 'info');
      expect('${note.data['body']}', contains('reject.sales_return_draft'));
      expect('${note.data['body']}', contains(phone.deviceId));
      final ledger = await db.remoteCommand(item['id'] as String);
      expect(ledger?['status'], 'done');
      expect(ledger?['payload_json'], contains('"sig"'));
    });

    test('the unsigned fields a cloud relays beside the envelope are ignored', () async {
      final item = await reject(draft: 1);
      item['type'] = 'approve.sales_return_draft';
      item['params'] = {'draftId': '2', 'reason': 'evil'};
      item['expectedVersion'] = 99;
      final result = await executor.execute(item);
      expect(result['status'], 'done', reason: '$result');
      expect(await draftStatus(1), ReturnRecordStatus.rejected.name);
      expect(await draftStatus(2), ReturnRecordStatus.draft.name);
    });

    test('identical replay returns the stored result and runs nothing twice', () async {
      final item = await reject();
      final first = await executor.execute(item);
      final again = await executor.execute(jsonDecode(jsonEncode(item)) as Map<String, dynamic>);
      expect(again, first);
      expect(await audits(AdminCommandAlerts.auditExecuted), 1);
      expect(await ledgerRows(), 1);
    });
  });

  group('a malicious cloud', () {
    Future<void> expectRefused(Map<String, dynamic> item, String code, {int ledger = 0}) async {
      final result = await executor.execute(item);
      expect(result, {'status': 'rejected', 'reason': code});
      expect(await draftStatus(1), ReturnRecordStatus.draft.name, reason: 'no effect on data');
      expect(await ledgerRows(), ledger);
      expect(await audits(AdminCommandAlerts.auditRejected), 1);
    }

    test('injects a command with no signature → unsigned_command', () async {
      final legacy = {
        'id': SignedAdminHarness.idFor('legacy'),
        'type': 'reject.sales_return_draft',
        'params': {'draftId': '1', 'reason': 'x'},
        'expectedVersion': 0,
        'user': {'globalId': userGid},
      };
      await expectRefused(legacy, CommandRejectCodes.unsignedCommand);
    });

    test('injects an envelope with an empty signature → unsigned_command', () async {
      final item = await phone.relayItem(
        id: SignedAdminHarness.idFor('nosig'),
        type: 'reject.sales_return_draft',
        params: {'draftId': '1', 'reason': 'x'},
        ev: 0,
        now: clock,
        sign: false,
      );
      await expectRefused(item, CommandRejectCodes.unsignedCommand);
    });

    test('alters params inside the envelope → signature_invalid + security alert', () async {
      final item = await reject(draft: 2);
      ((item['envelope'] as Map)['params'] as Map)['draftId'] = '1';
      await expectRefused(item, CommandRejectCodes.signatureInvalid);
      expect(await notes('security'), 1);
      expect(await draftStatus(2), ReturnRecordStatus.draft.name);
    });

    test('alters expectedVersion, type, uid, exp or pinAt → signature_invalid', () async {
      final edits = <String, Object?>{'ev': 5, 'type': 'approve.sales_return_draft', 'uid': 'other', 'exp': 1, 'pinAt': 2};
      for (final e in edits.entries) {
        final item = await reject(id: SignedAdminHarness.idFor('alter-${e.key}'));
        (item['envelope'] as Map)[e.key] = e.value;
        final result = await executor.execute(item);
        expect(result['reason'], CommandRejectCodes.signatureInvalid, reason: e.key);
      }
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
      expect(await ledgerRows(), 0);
    });

    test('replays a signed command under a new id → signature_invalid', () async {
      final item = await reject();
      (item['envelope'] as Map)['id'] = SignedAdminHarness.idFor('fresh-nonce');
      await expectRefused(item, CommandRejectCodes.signatureInvalid);
    });

    test('same id, different signed bytes → command_id_conflict, first result stands', () async {
      final id = SignedAdminHarness.idFor('same-id');
      final first = await executor.execute(await reject(id: id, draft: 1));
      expect(first['status'], 'done');
      final other = await executor.execute(await reject(id: id, draft: 2));
      expect(other, {'status': 'rejected', 'reason': 'command_id_conflict'});
      expect(await draftStatus(2), ReturnRecordStatus.draft.name);
    });

    test('relays the command as another user → user_mismatch', () async {
      final item = await reject();
      item['user'] = {'globalId': 'someone-else'};
      await expectRefused(item, CommandRejectCodes.userMismatch, ledger: 1);
    });

    test('signs with a key the desktop never pinned → signature_invalid', () async {
      final rogue = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => 200 - i));
      final item = await phone.relayItem(
        id: SignedAdminHarness.idFor('rogue'),
        type: 'reject.sales_return_draft',
        params: {'draftId': '1', 'reason': 'x'},
        ev: 0,
        now: clock,
        signer: rogue,
      );
      await expectRefused(item, CommandRejectCodes.signatureInvalid);
      expect(await notes('security'), 1);
    });

    test('addresses another desktop → audience_mismatch + security alert', () async {
      final item = await phone.relayItem(
        id: SignedAdminHarness.idFor('aud'),
        type: 'reject.sales_return_draft',
        params: {'draftId': '1', 'reason': 'x'},
        ev: 0,
        now: clock,
        aud: 'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF',
      );
      await expectRefused(item, CommandRejectCodes.audienceMismatch);
      expect(await notes('security'), 1);
    });

    test('a desktop without a usable signing key refuses everything', () async {
      final blind = AdminCommandExecutor(db, null, () async => null, () => clock);
      final result = await blind.execute(await reject());
      expect(result['reason'], CommandRejectCodes.audienceMismatch);
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
    });

    test('names a device the desktop never confirmed → device_key_unverified', () async {
      final stranger = await SignedAdminHarness.create(
        userGlobalId: userGid,
        deviceId: 'phone-unconfirmed',
        phoneSeed: 40,
        desktopSeed: 3,
      );
      final item = await stranger.relayItem(
        id: SignedAdminHarness.idFor('unconfirmed'),
        type: 'reject.sales_return_draft',
        params: {'draftId': '1', 'reason': 'x'},
        ev: 0,
        now: clock,
      );
      await expectRefused(item, CommandRejectCodes.deviceKeyUnverified);
    });

    test('after a desktop key rotation the registry is empty: no phone can command', () async {
      final item = await reject();
      await AdminDeviceKeys(db, now: () => clock).clearAll();
      await expectRefused(item, CommandRejectCodes.deviceKeyUnverified);
    });

    test('a device revoked locally can no longer command, even a valid signature', () async {
      final item = await reject();
      await AdminDeviceKeys(db, now: () => clock).revokeLocally(phone.deviceId);
      await expectRefused(item, CommandRejectCodes.deviceRevoked);
    });
  });

  group('time and PIN rules', () {
    Future<Map<String, dynamic>> timed({int? iat, int? exp, int? pinAt, String label = 't'}) => phone.relayItem(
      id: SignedAdminHarness.idFor('$label-$iat-$exp-$pinAt'),
      type: 'reject.sales_return_draft',
      params: {'draftId': '1', 'reason': 'x'},
      ev: 0,
      iat: iat,
      exp: exp,
      pinAt: pinAt,
      now: clock,
    );

    final nowMs = DateTime.utc(2026, 11, 17, 10).millisecondsSinceEpoch;
    const week = 7 * 24 * 3600 * 1000;
    const slack = 2 * 60 * 1000;

    test('1 ms past exp + 2 min slack → command_expired (stored in the ledger)', () async {
      final exp = nowMs - slack - 1;
      final item = await timed(iat: exp - week, exp: exp, pinAt: exp - week - 1000);
      final result = await executor.execute(item);
      expect(result, {'status': 'rejected', 'reason': CommandRejectCodes.commandExpired});
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
      expect(await ledgerRows(), 1, reason: 'signature was valid: the id is recorded');
      expect(await executor.execute(item), result, reason: 'replay returns the stored refusal');
    });

    test('exactly at exp + 2 min the command is still accepted', () async {
      final exp = nowMs - slack;
      final item = await timed(iat: exp - week, exp: exp, pinAt: exp - week - 1000);
      expect((await executor.execute(item))['status'], 'done');
    });

    test('iat more than 5 min ahead of the desktop clock → clock_skew', () async {
      final iat = nowMs + 5 * 60 * 1000 + 1;
      final result = await executor.execute(await timed(iat: iat, pinAt: iat - 1000));
      expect(result['reason'], CommandRejectCodes.clockSkew);
    });

    test('exp − iat above 7 days → invalid_expiry', () async {
      final result = await executor.execute(await timed(iat: nowMs, exp: nowMs + week + 1, pinAt: nowMs - 1000));
      expect(result['reason'], CommandRejectCodes.invalidExpiry);
    });

    test('PIN entered more than 5 min before iat → pin_required; exactly 5 min is fine', () async {
      final stale = await executor.execute(await timed(iat: nowMs, pinAt: nowMs - 5 * 60 * 1000 - 1));
      expect(stale['reason'], CommandRejectCodes.pinRequired);
      final edge = await executor.execute(await timed(iat: nowMs, pinAt: nowMs - 5 * 60 * 1000, label: 'edge'));
      expect(edge['status'], 'done', reason: '$edge');
    });

    test('a pinAt later than iat → pin_required', () async {
      final result = await executor.execute(await timed(iat: nowMs, pinAt: nowMs + 1));
      expect(result['reason'], CommandRejectCodes.pinRequired);
    });
  });

  group('kill switch', () {
    test('off → every command is refused with remote_commands_disabled; on → it runs again', () async {
      await AdminRemoteCommandsSwitch.setEnabled(db, false);
      final item = await reject();
      expect(await executor.execute(item), {'status': 'rejected', 'reason': CommandRejectCodes.remoteCommandsDisabled});
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
      expect(await audits(AdminCommandAlerts.auditRejected), 1);
      await AdminRemoteCommandsSwitch.setEnabled(db, true);
      expect((await executor.execute(item))['status'], 'done');
    });

    test('is on only after the explicit opt-in done in setUp; off by default (see m5_admin_kill_switch_default_off_test)', () async {
      expect(await AdminRemoteCommandsSwitch.isEnabled(db), isTrue);
      await db.customStatement('DELETE FROM settings WHERE key = ?', [AdminRemoteCommandsSwitch.settingKey]);
      expect(await AdminRemoteCommandsSwitch.isEnabled(db), isFalse);
    });
  });

  group('retention', () {
    test('a ledger row survives until exp + 1 day, then may go', () async {
      final item = await reject();
      await executor.execute(item);
      final exp = (item['envelope'] as Map)['exp'] as int;
      final dayMs = AdminCommandRetention.grace.inMilliseconds;
      DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      expect(await AdminCommandRetention.purge(db, at(exp)), 0);
      expect(await AdminCommandRetention.purge(db, at(exp + dayMs)), 0, reason: 'exactly exp + 1 day: kept');
      expect(await ledgerRows(), 1);
      expect(await AdminCommandRetention.purge(db, at(exp + dayMs + 1)), 1);
      expect(await ledgerRows(), 0);
    });

    test('the executor never purges a row that can still be replayed', () async {
      final item = await reject();
      await executor.execute(item);
      final later = AdminCommandExecutor(db, null, phone.audienceProvider, () => clock.add(const Duration(days: 6)));
      await later.execute(await reject(id: SignedAdminHarness.idFor('another')));
      expect(await db.remoteCommand(item['id'] as String), isNotNull);
    });
  });

  group('audit of every command', () {
    test('a rejection is logged with id, device, fingerprint and reason', () async {
      final item = await reject();
      (item['envelope'] as Map)['pinAt'] = 1;
      await executor.execute(item);
      final row = await db
          .customSelect("SELECT description FROM activity_logs WHERE action = 'remote_command_rejected'")
          .getSingle();
      final text = '${row.data['description']}';
      expect(text, contains(item['id'] as String));
      expect(text, contains(phone.deviceId));
      expect(text, contains(CommandRejectCodes.signatureInvalid));
    });
  });
}
