// Round12 probe: production AdminCommandExecutor rejects unsigned / expired /
// revoked-device / wrong-audience commands. In-memory DB (no PG, no phone).
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';
import '../integration_devices/support/signed_admin_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('round12 negative command probe', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    await db.ensureRemoteCommandsSchema();
    final clock = DateTime.utc(2026, 11, 18, 10);
    final phone = await SignedAdminHarness.create(userGlobalId: 'r12-user');
    await AdminRemoteCommandsSwitch.setEnabled(db, true); // RC1: off by default; the owner opts in explicitly
    await phone.trust(db, now: () => clock);
    final ex = AdminCommandExecutor(db, null, phone.audienceProvider, () => clock);
    final out = <String, Object?>{};
    Future<Map<String, dynamic>> item(String label, {int? exp, bool sign = true, String? aud}) =>
        phone.relayItem(
          id: SignedAdminHarness.idFor('r12-$label'),
          type: 'journal.approve',
          params: {'entryId': '999', 'branchId': 1},
          ev: 0,
          now: clock,
          exp: exp,
          sign: sign,
          aud: aud,
        );
    out['unsigned'] = await ex.execute(await item('unsigned', sign: false));
    out['expired'] = await ex.execute(
      await item('expired', exp: clock.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch),
    );
    out['wrong_audience'] = await ex.execute(await item('aud', aud: 'DEADBEEF'));
    final tampered = await item('tamper');
    (tampered['envelope'] as Map)['params'] = {'entryId': '1000', 'branchId': 1};
    out['tampered_params'] = await ex.execute(tampered);
    await AdminDeviceKeys(db, now: () => clock).revokeLocally(phone.deviceId);
    out['revoked_device'] = await ex.execute(await item('revoked'));
    final rows = await db.customSelect('SELECT COUNT(*) AS n FROM remote_commands').getSingle();
    out['remote_commands_rows'] = rows.data['n'];
    File(r'D:\qa\phone_round12\negative-results.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(out));
    for (final e in out.entries) {
      stdout.writeln('NEG ${e.key}: ${e.value}');
    }
  });
}
