import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/trial/trial_limits.dart';
import 'package:picpos_erp/core/trial/trial_policy.dart';
import 'package:picpos_erp/core/trial/trial_state.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/sync/strategies/setting_sync_strategy.dart';
import 'package:shelf/shelf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('upgrade cutoff and independently counted API journal survive reopen', () async {
    TrialState.enforcementEnabled = true;
    TrialState.isActivatedCached = false;
    TrialState.activePolicy = TrialPolicy.defaultTrial;
    final directory = Directory.systemTemp.createTempSync('trial_journal_reopen_');
    final file = File('${directory.path}${Platform.pathSeparator}journal.sqlite');
    var db = AppDatabase.withExecutor(NativeDatabase(file));
    addTearDown(() async {
      await db.close();
      directory.deleteSync(recursive: true);
      TrialState.enforcementEnabled = false;
      TrialState.isActivatedCached = false;
      TrialState.activePolicy = TrialPolicy.defaultTrial;
    });
    await db.syncDefaultAccounts();
    for (var n = 0; n < 3; n++) {
      await db.into(db.journalEntries).insert(JournalEntriesCompanion.insert(
        entryNumber: 'LEGACY-$n', entryDate: DateTime(2025),
        referenceType: Value(['daily', 'adjustment', 'salary'][n]),
      ));
    }
    expect((await db.trialUsage()).journalEntries, 0);
    final accounts = await db.select(db.accounts).get();
    final leaves = accounts.where((a) => !accounts.any((c) => c.parentId == a.id)).toList();
    final lines = [JournalLine(accountId: leaves[0].id, debit: 1),
      JournalLine(accountId: leaves[1].id, credit: 1)];
    final user = (await db.select(db.users).get()).first;
    final response = await ApiHandler(db).buildRouter().call(Request(
      'POST', Uri.parse('http://localhost/api/journals'),
      context: {ApiUserCtx.userIdKey: user.id},
      body: jsonEncode({
        'description': 'unverified client source', 'isAutoPosted': true,
        'referenceType': 'stock_adjustment', 'referenceId': 98765,
        'globalId': 'persist-client-journal',
        'lines': [for (final line in lines)
          {'accountId': line.accountId, 'debit': line.debit, 'credit': line.credit}],
      }),
    ));
    expect(response.statusCode, 200, reason: await response.readAsString());
    await db.createJournalEntry(description: 'new daily', date: DateTime.now(),
      lines: lines, referenceType: 'daily');
    expect((await db.trialUsage()).journalEntries, 2);
    await db.close();

    db = AppDatabase.withExecutor(NativeDatabase(file));
    expect((await db.trialUsage()).journalEntries, 2);
    expect(await db.getSettingValue(trialManualGrandfatherSetting), '3');
    await SettingSyncStrategy(db).syncFromJson({
      'settings': {trialManualGrandfatherSetting: '999999'},
    });
    expect(await db.getSettingValue(trialManualGrandfatherSetting), '3');
    final entry = await (db.select(db.journalEntries)
          ..where((j) => j.globalId.equals('persist-client-journal'))).getSingle();
    expect(entry.referenceType, 'stock_adjustment');
    expect(entry.referenceId, 98765);
    expect(entry.isAutoPosted, true);
    while ((await db.trialUsage()).journalEntries < 50) {
      await db.createJournalEntry(description: 'new salary', date: DateTime.now(),
        lines: lines, referenceType: 'salary');
    }
    await expectLater(db.createJournalEntry(description: '51st', date: DateTime.now(),
      lines: lines, referenceType: 'adjustment'), throwsA(isA<TrialLimitException>()));
    expect((await db.trialUsage()).journalEntries, 50);
  });
}
