import 'package:drift/drift.dart';

import '../../core/trial/trial_limits.dart';
import '../../core/trial/trial_state.dart';
import '../../data/database/database.dart';

/// Local numeric source IDs cannot establish replay identity across databases.
class TrialJournalSourceConflict implements Exception {
  const TrialJournalSourceConflict();

  static const code = trialJournalSourceIdentityCode;

  @override
  String toString() => 'تعذر إثبات هوية مصدر القيد؛ أعد المزامنة بمعرّف القيد الأصلي.';
}

/// Keep accounting classification independent of the server's trial counter.
/// Only the route's globalId lookup can acknowledge a client journal replay.
Future<int> createClientJournal(
  AppDatabase db,
  ({String? type, int? id, bool auto}) source,
  Future<int> Function() create,
) async {
  if (!TrialState.limitsActive) return create();
  return db.transaction(() async {
    await db.enforceTrialLimit(TrialLimitKind.journalEntries);
    await _rejectAmbiguousReference(db, source);
    final entryId = await create();
    await (db.update(db.journalEntries)..where((j) => j.id.equals(entryId)))
        .write(const JournalEntriesCompanion(
      idempotencyKey: Value(trialClientJournalMarker),
    ));
    return entryId;
  });
}

Future<void> _rejectAmbiguousReference(
  AppDatabase db,
  ({String? type, int? id, bool auto}) source,
) async {
  if (!source.auto || source.type == null || source.id == null ||
      kMultiJeReferenceTypes.contains(source.type)) return;
  final types = <String>{source.type!};
  if (source.type == 'sale' || source.type == 'sales_invoice') {
    types.addAll(['sale', 'sales_invoice']);
  }
  if (source.type == 'purchase' || source.type == 'purchase_invoice') {
    types.addAll(['purchase', 'purchase_invoice']);
  }
  final existing = await (db.select(db.journalEntries)
        ..where((j) => j.referenceType.isIn(types) &
            j.referenceId.equals(source.id!) & j.isAutoPosted.equals(true))
        ..limit(1))
      .getSingleOrNull();
  if (existing != null) throw const TrialJournalSourceConflict();
}
