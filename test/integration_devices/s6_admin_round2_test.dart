// Review round 2 (N2–N5 and the local kill-switch audit): a hostile cloud, an
// outage of the PostgreSQL host, a flood. Each test is written to fail on the
// code that preceded the fix.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/warehouse_permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/pg_config.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/accounting_service.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_alerts.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';
import 'package:picpos_erp/services/offline_fallback_sync_service.dart';
import 'package:picpos_erp/services/secure_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/signed_admin_commands.dart';

class _Accounting implements AccountingService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Secure implements SecureStorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SignedAdminHarness phone;
  late AdminCommandExecutor executor;
  late DateTime clock;
  late int officerId;
  const userGid = 'r2-approver';
  const ownerGid = 'r2-owner';
  const approverName = 'R2 Approver Display';
  const ownerName = 'R2 Owner Display';

  Future<void> grant(int roleId, String code) async {
    final existing = await (db.select(db.permissions)..where((p) => p.code.equals(code))).getSingleOrNull();
    final permissionId =
        existing?.id ??
        await db.into(db.permissions).insert(PermissionsCompanion.insert(code: code, name: code, category: 'test'));
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(roleId: roleId, permissionId: permissionId));
  }

  Future<int> user(String name, int roleId, {String? gid, String? display}) async {
    final id = await db.createUser(username: name, password: 'r2-pw-$name-9X', displayName: display ?? name, roleId: roleId);
    if (gid != null) await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [gid, id]);
    return id;
  }

  Future<int> count(String sql) async => (await db.customSelect(sql).getSingle()).read<int>('n');
  Future<String?> draftStatus(int id) async => (await db.getReturnDraft(id))?.status.name;

  Future<Map<String, dynamic>> reject({String? id, int draft = 1}) => phone.relayItem(
    id: id ?? SignedAdminHarness.idFor('r2-${DateTime.now().microsecondsSinceEpoch}'),
    type: 'reject.sales_return_draft',
    params: {'draftId': '$draft', 'reason': 'r2'},
    ev: 0,
    now: clock,
  );

  Future<int> rejectedRows() => count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'remote_command_rejected'");
  Future<int> notes(String type) => count(
    "SELECT COUNT(*) AS n FROM notifications WHERE type = '$type' AND related_entity_type = 'remote_command' AND user_id = $officerId",
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PostgresConfig.setOfflineFallback(false);
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    clock = DateTime.utc(2026, 11, 17, 10);
    final approverRole = await db.insertRole(name: 'r2_approver');
    for (final code in [PermissionCodes.mobileAdminAccess, PermissionCodes.dashboardAccess, PermissionCodes.salesReturnApprove]) {
      await grant(approverRole, code);
    }
    await user('r2_approver', approverRole, gid: userGid, display: approverName);
    await user('r2_owner', approverRole, gid: ownerGid, display: ownerName);
    await db.setSetting('mobile_admin_user_$userGid', r'pbkdf2$120000$test$hash');
    await db.setSetting('mobile_admin_user_$ownerGid', r'pbkdf2$120000$test$hash');
    final officerRole = await db.insertRole(name: 'r2_officer');
    await grant(officerRole, WarehousePermissionCodes.devicesPairManage);
    officerId = await user('r2_officer', officerRole);
    await db.ensureReturnDraftsSchema();
    for (final g in ['r2-draft-1', 'r2-draft-2']) {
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
  tearDown(() async {
    await PostgresConfig.setOfflineFallback(false);
    await db.close();
  });

  group('N2: PostgreSQL outage and return', () {
    test('while the host runs on its SQLite fallback no command is processed; it stays for redelivery', () async {
      await PostgresConfig.setOfflineFallback(true);
      final item = await reject();
      final first = await executor.execute(item);
      expect(first['status'], isNot(anyOf('done', 'rejected')), reason: 'a non-final status leaves it to the relay: $first');
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
      expect(await count('SELECT COUNT(*) AS n FROM remote_commands'), 0);
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action LIKE 'remote_command_%'"), 0);

      await PostgresConfig.setOfflineFallback(false); // PG is back
      final retry = await executor.execute(item);
      expect(retry['status'], 'done', reason: '$retry');
      expect(await draftStatus(1), ReturnRecordStatus.rejected.name);
    });

    test('shouldUploadSetting: only restricting values of the admin keys travel back', () {
      bool up(String k, String? v) => OfflineFallbackSyncService.shouldUploadSetting(k, v);
      expect(up(AdminRemoteCommandsSwitch.settingKey, 'false'), isTrue);
      expect(up(AdminRemoteCommandsSwitch.settingKey, 'true'), isFalse);
      expect(up(AdminRemoteCommandsSwitch.settingKey, null), isFalse);
      expect(up('mobile_admin_user_gid-1', ''), isTrue);
      expect(up('mobile_admin_user_gid-1', r'pbkdf2$1$a$b'), isFalse);
      expect(up('company_name', 'Acme'), isTrue);
      expect(up('_watermark__sales_invoices', '5'), isFalse);
    });

    test('outage → owner switches commands off and disables a phone user → return: PG says off/disabled', () async {
      // `pg` stands in for the PostgreSQL side; `db` is the SQLite fallback copy.
      final pg = AppDatabase.forTesting();
      addTearDown(pg.close);
      await pg.setSetting('mobile_admin_user_$userGid', r'pbkdf2$120000$test$hash');
      await pg.setSetting('mobile_admin_user_$ownerGid', r'pbkdf2$120000$test$hash');
      await pg.setSetting('company_name', 'Before');

      await AdminRemoteCommandsSwitch.setEnabled(db, false); // during the outage
      await db.setSetting('mobile_admin_user_$ownerGid', ''); // disableMobile writes ''
      await db.setSetting('company_name', 'After');
      await db.setSetting('mobile_admin_user_$userGid', r'pbkdf2$forged$a$b'); // an activating value must not travel

      final synced = await OfflineFallbackSyncService.instance.syncTableForTest(db, pg, 'settings', DateTime.utc(2026));
      expect(synced, greaterThan(0));

      expect(await pg.getSettingValue(AdminRemoteCommandsSwitch.settingKey), 'false');
      expect(await pg.getSettingValue('mobile_admin_user_$ownerGid'), '');
      expect(await pg.getSettingValue('mobile_admin_user_$userGid'), r'pbkdf2$120000$test$hash', reason: 'activating values are not uploaded');
      expect(await pg.getSettingValue('company_name'), 'After');
    });
  });

  group('N3: user_mismatch is never attributed to the claimed uid', () {
    test('cloud says another user than the one the envelope names', () async {
      final item = await reject();
      item['user'] = {'globalId': ownerGid};
      final r = await executor.execute(item);
      expect(r['reason'], CommandRejectCodes.userMismatch);
      final row = await db.customSelect("SELECT user_id, user_name, description FROM activity_logs WHERE action = 'remote_command_rejected'").getSingle();
      expect(row.data['user_id'], isNull);
      expect(row.data['user_name'], 'system');
      expect('${row.data['description']}', isNot(contains(approverName)));
      expect('${row.data['description']}', isNot(contains(ownerName)));
      for (final b in await db.customSelect("SELECT body FROM notifications WHERE related_entity_type = 'remote_command'").get()) {
        expect('${b.data['body']}', isNot(contains(ownerName)));
        expect('${b.data['body']}', isNot(contains(approverName)));
      }
    });

    test('a verified device signs an envelope claiming the owner: the owner is not named', () async {
      final item = await phone.relayItem(
        id: SignedAdminHarness.idFor('claims-owner'),
        type: 'reject.sales_return_draft',
        params: {'draftId': '1', 'reason': 'x'},
        ev: 0,
        uid: ownerGid, // signed by the employee's phone, naming the owner
        now: clock,
      );
      final r = await executor.execute(item);
      expect(r['reason'], CommandRejectCodes.userMismatch);
      final row = await db.customSelect("SELECT user_id, user_name FROM activity_logs WHERE action = 'remote_command_rejected'").getSingle();
      expect(row.data['user_id'], isNull);
      expect(row.data['user_name'], 'system');
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
    });
  });

  group('N4: a reserved budget for security alerts', () {
    test('ordinary rejections exhaust their own budget; a later security alert still arrives', () async {
      await AdminRemoteCommandsSwitch.setEnabled(db, false);
      for (var i = 0; i < 15; i++) {
        await executor.execute({'id': SignedAdminHarness.idFor('o$i'), 'envelope': {'did': 'ordinary-$i'}});
      }
      expect(await notes('warning'), AdminCommandAlerts.notifyBudget, reason: 'ordinary budget is spent');
      expect(await notes('security'), 0);

      await AdminRemoteCommandsSwitch.setEnabled(db, true);
      await executor.execute({'id': 'a' * 32, 'envelope': {'x': 1}, 'user': {'globalId': userGid}}); // unsigned
      expect(await notes('security'), 1, reason: 'security alert is not starved by ordinary ones');
    });

    test('a security flood cannot exceed its own budget either', () async {
      for (var i = 0; i < 40; i++) {
        await executor.execute({'id': SignedAdminHarness.idFor('s$i'), 'envelope': {'did': 'forged-$i'}, 'user': {'globalId': 'x'}});
      }
      expect(await notes('security'), AdminCommandAlerts.notifyBudget);
    });
  });

  group('N5: audit rate limit, kill switch stops the flood, attacker text is bounded', () {
    test('60 forged items → one audit row per reason per window, with a count in the next one', () async {
      for (var i = 0; i < 60; i++) {
        await executor.execute({'id': SignedAdminHarness.idFor('f$i'), 'envelope': {'did': 'one-device'}, 'user': {'globalId': 'x'}});
      }
      expect(await rejectedRows(), 1);
      clock = clock.add(AdminCommandAlerts.auditWindow + const Duration(seconds: 1));
      await executor.execute({'id': 'b' * 32, 'envelope': {'did': 'one-device'}, 'user': {'globalId': 'x'}});
      expect(await rejectedRows(), 2);
      final last = await db.customSelect("SELECT description FROM activity_logs WHERE action = 'remote_command_rejected' ORDER BY id DESC LIMIT 1").getSingle();
      expect('${last.data['description']}', contains('59'), reason: 'the suppressed count is not lost');
    });

    test('kill switch off: a 200-item flood writes no per-item rows and no ledger rows', () async {
      await AdminRemoteCommandsSwitch.setEnabled(db, false);
      final before = await count('SELECT COUNT(*) AS n FROM activity_logs');
      for (var i = 0; i < 200; i++) {
        await executor.execute(await reject(id: SignedAdminHarness.idFor('off$i')));
      }
      final after = await count('SELECT COUNT(*) AS n FROM activity_logs');
      expect(after - before, lessThanOrEqualTo(1));
      expect(await count('SELECT COUNT(*) AS n FROM remote_commands'), 0);
      expect(await draftStatus(1), ReturnRecordStatus.draft.name);
    });

    test('attacker-chosen fields are truncated and never reach the security notification', () async {
      final long = 'Z' * 5000;
      await executor.execute({
        'id': 'c' * 32,
        'envelope': {'id': long, 'type': '${long}T', 'did': '${long}D', 'uid': '${long}U'},
      });
      final row = await db.customSelect("SELECT description FROM activity_logs WHERE action = 'remote_command_rejected'").getSingle();
      expect('${row.data['description']}'.length, lessThan(800));
      final bodies = await db.customSelect("SELECT body FROM notifications WHERE type = 'security'").get();
      expect(bodies, isNotEmpty);
      for (final b in bodies) {
        expect('${b.data['body']}', isNot(contains('ZZZZ')));
      }
    });

    test('control characters are stripped from audited fields', () async {
      await executor.execute({
        'id': 'd' * 32,
        'envelope': {'did': 'dev\u0000\n\u202Eice', 'type': 'x\ty'},
      });
      final row = await db.customSelect("SELECT description FROM activity_logs WHERE action = 'remote_command_rejected'").getSingle();
      final text = '${row.data['description']}';
      expect(text, isNot(contains('\u0000')));
      expect(text, isNot(contains('\n')));
      expect(text, isNot(contains('\u202E')));
    });
  });

  group('local kill-switch change is audited', () {
    test('toggling from the desktop UI controller writes an activity row each time', () async {
      final controller = CloudLinkController(db, _Accounting(), _Secure());
      await controller.setAdminRemoteCommandsEnabled(false);
      await controller.setAdminRemoteCommandsEnabled(true);
      final rows = await db.customSelect("SELECT description FROM activity_logs WHERE action = 'admin_remote_commands_switch' ORDER BY id").get();
      expect(rows, hasLength(2));
      expect('${rows.first.data['description']}', contains('معطّل'));
      expect('${rows.last.data['description']}', contains('مفعّل'));
      expect(await AdminRemoteCommandsSwitch.isEnabled(db), isTrue);
    });

    test('a no-op toggle is not noise', () async {
      final controller = CloudLinkController(db, _Accounting(), _Secure());
      await controller.setAdminRemoteCommandsEnabled(true); // already enabled
      expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = 'admin_remote_commands_switch'"), 0);
    });
  });
}
