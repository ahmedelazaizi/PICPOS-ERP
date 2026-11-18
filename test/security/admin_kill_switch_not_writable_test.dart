// Review I3: the admin kill switch and the per-user mobile-admin password
// mirror are host-local. They cannot be written by POST /api/settings, nor
// overwritten by a sync from another terminal; only the local desktop UI
// (db.setSetting through AdminRemoteCommandsSwitch) changes them.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';
import 'package:picpos_erp/services/sync/strategies/setting_sync_strategy.dart';
import 'package:shelf/shelf.dart';

void main() {
  late AppDatabase db;
  late ApiDataHandler handler;
  late int adminId;

  setUp(() async {
    db = AppDatabase.forTesting();
    handler = ApiDataHandler(db, {});
    adminId = (await (db.select(db.users)
              ..where((u) => u.username.equals('admin')))
            .getSingle())
        .id;
  });
  tearDown(() async => db.close());

  Request post(Map<String, dynamic> body) => Request(
        'POST',
        Uri.parse('http://localhost:8080/api/settings'),
        body: jsonEncode(body),
        context: {ApiUserCtx.userIdKey: adminId},
      );

  test('POST /api/settings refuses to re-enable the kill switch', () async {
    await AdminRemoteCommandsSwitch.setEnabled(db, false); // the owner's local act
    final res = await handler.postSettings(post({
      AdminRemoteCommandsSwitch.settingKey: 'true',
      'company_name': 'Acme',
    }));
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    expect(res.statusCode, 200);
    expect(body['blocked'], contains(AdminRemoteCommandsSwitch.settingKey));
    expect(body['saved'], 1);
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isFalse);
  });

  test('POST /api/settings refuses mobile_admin_user_* (any user)', () async {
    final res = await handler.postSettings(post({
      'mobile_admin_user_gid-1': r'pbkdf2$forged',
      'mobile_admin_user_gid-2': '',
    }));
    final body = jsonDecode(await res.readAsString()) as Map<String, dynamic>;
    expect(body['saved'], 0);
    expect(body['blocked'], hasLength(2));
    expect(await db.getSettingValue('mobile_admin_user_gid-1'), isNull);
  });

  test('a sync from another terminal cannot flip them either', () async {
    await AdminRemoteCommandsSwitch.setEnabled(db, false);
    await SettingSyncStrategy(db).syncFromJson({
      'settings': {
        AdminRemoteCommandsSwitch.settingKey: 'true',
        'mobile_admin_user_gid-9': 'x',
        'company_name': 'FromHost',
      },
    });
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isFalse);
    expect(await db.getSettingValue('mobile_admin_user_gid-9'), isNull);
    expect(await db.getSettingValue('company_name'), 'FromHost');
  });

  test('the local desktop path still works', () async {
    await AdminRemoteCommandsSwitch.setEnabled(db, false);
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isFalse);
    await AdminRemoteCommandsSwitch.setEnabled(db, true);
    expect(await AdminRemoteCommandsSwitch.isEnabled(db), isTrue);
  });

  test('isAdminSecuritySettingKey names exactly these keys', () {
    expect(isAdminSecuritySettingKey('admin_remote_commands_enabled'), isTrue);
    expect(isAdminSecuritySettingKey('mobile_admin_user_x'), isTrue);
    expect(isAdminSecuritySettingKey('company_name'), isFalse);
    expect(isHostOwnedSettingKey('mobile_admin_user_x'), isTrue);
  });
}
