import 'package:drift/drift.dart';

import '../../core/trial/manual_journal_source.dart';
import '../../core/trial/trial_state.dart';
import 'database.dart';

/// Only the newly recognised desktop labels are grandfathered. The old NULL
/// manual counter and server-marked API creations retain their lifetime count.
Future<int> trialJournalGrandfatherId(AppDatabase db) async {
  final stored = await db.getSettingValue(trialManualGrandfatherSetting);
  if (stored != null) return int.parse(stored);
  if (!TrialState.limitsActive) return 0;
  return db.transaction(() async {
    final existing = await db.getSettingValue(trialManualGrandfatherSetting);
    if (existing != null) return int.parse(existing);
    final maxId = db.journalEntries.id.max();
    final lastId = await (db.selectOnly(db.journalEntries)..addColumns([maxId]))
        .map((row) => row.read(maxId) ?? 0)
        .getSingle();
    await db.into(db.settings).insert(
      SettingsCompanion.insert(key: trialManualGrandfatherSetting, value: Value('$lastId')),
      onConflict: DoNothing(target: [db.settings.key]),
    );
    return int.parse((await db.getSettingValue(trialManualGrandfatherSetting))!);
  });
}
