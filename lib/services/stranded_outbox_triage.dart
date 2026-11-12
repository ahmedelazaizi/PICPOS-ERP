// Stranded outbox triage (defect: "[SYNC-WARN] stranded outbox: N pending
// row(s) on server mode (non-client)" was logged on every boot and the rows
// stayed `pending` forever).
//
// Conservative policy — NOTHING is deleted, nothing financial is auto-resolved:
//  * a pending row whose write is provably already in the local database
//    (insert with a global id that exists in the target table) is marked
//    `synced` — it was applied locally, only the outbox mark was missing;
//  * every other pending row is moved to `dead_letter` with a clear reason, so
//    it leaves the pending counter but stays reviewable / retryable in the sync
//    screen («مراجعة/حذف الصفوف العالقة»);
//  * outbox payloads are API-call payloads, not table rows, so a blind replay
//    into the local database is NOT attempted.
// Every row is logged with table / operation / ids.
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart';

import '../core/logging/diagnostic_logger.dart';
import '../data/database/database.dart';
import 'delta_pull_service.dart' show kFinancialSyncTables;

class StrandedTriageResult {
  const StrandedTriageResult({
    this.alreadyApplied = 0,
    this.deadLettered = 0,
    this.financialDeadLettered = 0,
  });
  final int alreadyApplied;
  final int deadLettered;
  final int financialDeadLettered;
  int get total => alreadyApplied + deadLettered;
}

class StrandedOutboxTriage {
  StrandedOutboxTriage._();

  /// Rows moved to dead-letter by the last triage (drives the sync-screen banner).
  static final ValueNotifier<int> deadLetteredByTriage = ValueNotifier<int>(0);

  static final RegExp _identifier = RegExp(r'^[a-z][a-z0-9_]*$');

  static Future<StrandedTriageResult> run(AppDatabase db,
      {required String mode}) async {
    final rows = await (db.select(db.syncOutbox)
          ..where((t) => t.status.equals('pending')))
        .get();
    var applied = 0, dead = 0, financial = 0;
    for (final r in rows) {
      final isFinancial = kFinancialSyncTables.contains(r.targetTable) ||
          _looksFinancial(r.targetTable);
      final gid = _globalIdOf(r.payload);
      final already = r.operation == 'insert' &&
          gid != null &&
          await _existsLocally(db, r.targetTable, gid);
      final ids = 'outboxId=${r.id} table=${r.targetTable} op=${r.operation} '
          'recordId=${r.recordId} gid=${gid ?? '-'} '
          'idem=${r.idempotencyKey ?? '-'} financial=$isFinancial';
      if (already) {
        await db.markAsSyncSuccess(r.id, remoteId: r.recordId);
        applied++;
        await DiagnosticLogger.log('SYNC-STRANDED',
            '$ids action=already_applied_locally mode=$mode');
      } else {
        await db.markAsSyncDeadLetter(r.id,
            'STRANDED outbox row on $mode mode (not client): never drains; '
            'review or delete from the sync screen');
        dead++;
        if (isFinancial) financial++;
        await DiagnosticLogger.log('SYNC-STRANDED',
            '$ids action=dead_letter mode=$mode (kept, not deleted)');
      }
    }
    deadLetteredByTriage.value = dead;
    if (rows.isNotEmpty) {
      await DiagnosticLogger.log(
          'SYNC-WARN',
          'stranded outbox on $mode mode: ${rows.length} row(s) — '
          '$applied already applied locally, $dead moved to dead-letter '
          '($financial financial, kept for review). Open the sync screen: '
          'مراجعة/حذف الصفوف العالقة');
    }
    return StrandedTriageResult(
        alreadyApplied: applied,
        deadLettered: dead,
        financialDeadLettered: financial);
  }

  /// Outbox table names are API-level (`sales`, `journal_entries`, ...).
  static bool _looksFinancial(String t) =>
      t == 'sales' ||
      t == 'purchases' ||
      t.contains('journal') ||
      t.contains('payment') ||
      t.contains('safe') ||
      t.contains('invoice');

  static String? _globalIdOf(String payload) {
    try {
      final m = jsonDecode(payload);
      if (m is! Map) return null;
      final v = m['globalId'] ?? m['global_id'];
      return v is String && v.isNotEmpty ? v : null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _existsLocally(
      AppDatabase db, String table, String gid) async {
    if (!_identifier.hasMatch(table)) return false;
    try {
      final hit = await db.customSelect(
        'SELECT 1 AS x FROM $table WHERE global_id = ? LIMIT 1',
        variables: [Variable.withString(gid)],
      ).getSingleOrNull();
      return hit != null;
    } catch (_) {
      return false; // not a table / no global_id column => not provable
    }
  }
}
