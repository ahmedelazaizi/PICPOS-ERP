// Opt-in data preparation for phone round 13 (NOT a regression test, NOT a
// device-test pass). Runs production DAOs on the isolated desktop-side DB
// `picpos_qa_phone13_admin`: enables the admin remote-commands kill switch
// EXPLICITLY (it is OFF by default since 2f3e99e8) and seeds two NEW balanced
// draft journal entries (approve / reject). Idempotent via a settings guard.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_setting_keys.dart';
import '../../test/pg_e2e/pg_world.dart';

void main() {
  test(
    'seed round13 admin DB: switch=true + two draft journal entries',
    () async {
      expect(safePgConfig().database, 'picpos_qa_phone13_admin');
      final db = extraPg();
      addTearDown(db.close);
      await db.setSetting(kAdminRemoteCommandsSettingKey, 'true');
      expect(await db.getSettingValue('admin_remote_commands_enabled'), 'true');
      expect(await AdminRemoteCommandsSwitch.isEnabled(db), isTrue);
      if (await db.getSettingValue('phone13_admin_drafts') == null) {
        final accounts = await db.select(db.accounts).get();
        final debit = accounts.singleWhere((a) => a.code == '111-00006').id;
        final credit = accounts.singleWhere((a) => a.code == '4121').id;
        final cashier = (await db.select(db.users).get())
            .singleWhere((u) => u.username == 'cashier')
            .id;
        await db.transaction(() async {
          for (final action in ['approve', 'reject']) {
            await db.createDraftJournalEntry(
              description: 'PHONE13 $action one JOD',
              date: DateTime.now(),
              createdBy: cashier,
              lines: [
                JournalLine(accountId: debit, debit: 1),
                JournalLine(accountId: credit, credit: 1),
              ],
            );
          }
          await db.setSetting('phone13_admin_drafts', 'created');
        });
      }
      final rows = await db
          .customSelect(
            "SELECT id, description, status, is_posted FROM journal_entries "
            "WHERE description LIKE 'PHONE13 %' ORDER BY id",
          )
          .get();
      for (final r in rows) {
        // ignore: avoid_print
        print('ROUND13_DRAFT ${r.data}');
      }
      expect(rows, hasLength(2));
      File(r'D:\qa\phone_round13\admin-seed.txt').writeAsStringSync(
        rows.map((r) => r.data.toString()).join('\n'),
      );
    },
    timeout: Timeout.none,
  );
}
