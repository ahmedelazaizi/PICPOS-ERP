// RC1 default-deny: with no explicit owner choice the master switch is OFF, a
// perfectly valid signed command is refused with `remote_commands_disabled`,
// nothing runs, and the refusal is audited and announced to the device
// officer. Only the owner's explicit local "on" lets it run.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/warehouse_permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_alerts.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';

import 'support/signed_admin_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SignedAdminHarness phone;
  late AdminCommandExecutor executor;
  late DateTime clock;
  late int officerId;
  const userGid = 'm5-default-off';

  Future<void> grant(int roleId, String code) async {
    final existing = await (db.select(db.permissions)..where((p) => p.code.equals(code))).getSingleOrNull();
    final permissionId =
        existing?.id ??
        await db.into(db.permissions).insert(PermissionsCompanion.insert(code: code, name: code, category: 'test'));
    await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(roleId: roleId, permissionId: permissionId));
  }

  Future<int> user(String name, int roleId, {String? gid}) async {
    final id = await db.createUser(username: name, password: 'm5-pw-$name-9X', displayName: name, roleId: roleId);
    if (gid != null) await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [gid, id]);
    return id;
  }

  Future<int> count(String sql) async => (await db.customSelect(sql).getSingle()).read<int>('n');

  setUp(() async {
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    clock = DateTime.utc(2026, 11, 17, 10);
    final approverRole = await db.insertRole(name: 'do_approver');
    for (final code in [PermissionCodes.mobileAdminAccess, PermissionCodes.dashboardAccess, PermissionCodes.salesReturnApprove]) {
      await grant(approverRole, code);
    }
    await user('do_approver', approverRole, gid: userGid);
    await db.setSetting('mobile_admin_user_$userGid', r'pbkdf2$120000$test$hash');
    final officerRole = await db.insertRole(name: 'do_officer');
    await grant(officerRole, WarehousePermissionCodes.devicesPairManage);
    officerId = await user('do_officer', officerRole);
    await db.ensureReturnDraftsSchema();
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,branch_id,total,global_id,row_version) "
      "VALUES('sales','draft',9001,NULL,12.5,'do-draft-1',0)",
    );
    phone = await SignedAdminHarness.create(userGlobalId: userGid);
    await phone.trust(db, now: () => clock);
    executor = AdminCommandExecutor(db, null, phone.audienceProvider, () => clock);
    // NOTE: deliberately no AdminRemoteCommandsSwitch.setEnabled here.
  });
  tearDown(() => db.close());

  Future<Map<String, dynamic>> reject() => phone.relayItem(
    id: SignedAdminHarness.idFor('cmd-default-off'),
    type: 'reject.sales_return_draft',
    params: {'draftId': '1', 'reason': 'rc1'},
    ev: 0,
    now: clock,
  );

  test('without an explicit owner opt-in the switch is off', () async {
    expect(await db.getSettingValue(AdminRemoteCommandsSwitch.settingKey), isNull);
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isFalse);
  });

  test('a valid signed command is refused with remote_commands_disabled, audited and announced', () async {
    final item = await reject();
    expect(await executor.execute(item), {'status': 'rejected', 'reason': CommandRejectCodes.remoteCommandsDisabled});
    expect((await db.getReturnDraft(1))?.status.name, ReturnRecordStatus.draft.name, reason: 'nothing ran');
    expect(await count("SELECT COUNT(*) AS n FROM activity_logs WHERE action = '${AdminCommandAlerts.auditRejected}'"), 1);
    final text = (await db.customSelect("SELECT description FROM activity_logs WHERE action = '${AdminCommandAlerts.auditRejected}'").getSingle())
        .data['description'];
    expect('$text', contains(CommandRejectCodes.remoteCommandsDisabled));
    expect(
      await count(
        "SELECT COUNT(*) AS n FROM notifications WHERE related_entity_type = 'remote_command' AND user_id = $officerId",
      ),
      greaterThanOrEqualTo(1),
    );
  });

  test('an unrecognised stored value is still off; only an explicit true turns it on', () async {
    await db.setSetting(AdminRemoteCommandsSwitch.settingKey, 'yes');
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isFalse);
    await AdminRemoteCommandsSwitch.setEnabled(db, true);
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isTrue);
    expect((await executor.execute(await reject()))['status'], 'done');
    await AdminRemoteCommandsSwitch.setEnabled(db, false);
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isFalse);
  });
}
