import 'dart:convert';

import 'package:drift/drift.dart' show Value;

import 'database.dart';
import '../../core/trial/trial_limits.dart';
import '../../core/trial/trial_state.dart';
import '../../services/server_rejected_exception.dart';

ServerRejectedException? trialJournalSourceConflictOf(Object error) {
  if (!TrialState.limitsActive) return null;
  final refusal = serverRejectionOf(error);
  if (refusal == null || refusal.statusCode != 409 ||
      refusal.code != trialJournalSourceIdentityCode) return null;
  return refusal;
}

/// Deferred pushes must remain visible in the existing unresolved-conflict view,
/// even when their post-commit owner isolates the thrown job error.
Future<void> recordTrialJournalSourceConflict(
  AppDatabase db,
  int entryId,
  ServerRejectedException refusal,
) async {
  await db.into(db.syncConflictLog).insert(SyncConflictLogCompanion.insert(
    conflictTable: 'journals', recordId: '$entryId', resolution: 'skipped',
    clientPayload: jsonEncode({'entryId': entryId, 'code': refusal.code}),
    serverPayload: Value(refusal.body), reason: Value(refusal.message),
  ));
}

/// HTTP follows local commit. Notify even if a post-commit queue isolates the
/// job error; throwing the refusal does not roll back the committed local row.
bool reportTrialJournalRefusal(Object error) {
  if (!TrialState.limitsActive) return false;
  final refusal = serverRejectionOf(error);
  if (refusal?.statusCode != 402 || refusal?.code != TrialLimitException.code) {
    return false;
  }
  try {
    TrialEnforcer.onLimitReached?.call(_notification(refusal!));
  } catch (_) {
    // A UI failure must not replace the server's original terminal refusal.
  }
  return true;
}

TrialLimitException _notification(ServerRejectedException refusal) {
  final body = jsonDecode(refusal.body) as Map<String, dynamic>;
  final remaining = body['remaining'] as Map<String, dynamic>;
  final limit = body['limit'] as int;
  final policy = TrialState.activePolicy;
  return TrialLimitException(
    TrialLimitKind.journalEntries,
    limit,
    TrialUsage(
      journalEntries: _used(limit, remaining['journalEntries'] as int?),
      invoices: _used(policy.maxInvoices, remaining['invoices'] as int?),
      products: _used(policy.maxProducts, remaining['products'] as int?),
    ),
  );
}

int _used(int? limit, int? remaining) =>
    limit == null || remaining == null ? 0 : (limit - remaining).clamp(0, limit);
