// Failure policy of the delta pull (replaces the "advance anyway after 3
// held cycles" rule of DeltaPullFailureTracker, which skipped bad rows for good
// with only a one-line alert).
//
// * A row that fails to apply is kept in a retry list (a settings-key JSON map,
//   capped at [maxEntries]) and the table's watermark is HELD, so the next pull
//   re-fetches and retries it.
// * Only after [maxAttempts] failed pulls (spaced >= [minAttemptGap] apart, so
//   a burst of WebSocket-triggered pulls can't burn the budget) is the row
//   dead-lettered: logged as `[SYNC-DEAD-LETTER] table=.. id=.. reason=..` and
//   written to sync_conflict_log (resolution `dead_letter`, with the server
//   payload) so it shows in the sync conflicts screen. Only then may the
//   watermark move past it.
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';

import '../core/logging/diagnostic_logger.dart';
import '../data/database/database.dart';

class DeltaPullRetryLedger {
  DeltaPullRetryLedger({DateTime Function()? now}) : clock = now ?? DateTime.now;

  /// Time source (tests move it to space the attempts).
  @visibleForTesting
  DateTime Function() clock;

  static const String settingsKey = '_delta_pull_retry_v1';
  static const int maxEntries = 500;
  static const int maxAttempts = 5;
  static const Duration minAttemptGap = Duration(seconds: 30);
  static const int _maxPayloadChars = 4000;
  static const int _maxReasonChars = 300;

  final Map<String, List<_Failure>> _cycle = {};

  /// Start of a pull cycle for [table].
  void begin(String table) => _cycle[table] = [];

  /// A row of [table] failed to apply in the current cycle.
  void recordFailure(String table, Map<String, dynamic> row, Object error) {
    (_cycle[table] ??= []).add(_Failure(row, error));
  }

  int failuresOf(String table) => _cycle[table]?.length ?? 0;

  /// Persisted retry entries (for tests / diagnostics).
  Future<Map<String, Map<String, dynamic>>> load(AppDatabase db) async {
    final raw = await db.getSettingValue(settingsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in m.entries)
          e.key: Map<String, dynamic>.from(e.value as Map),
      };
    } catch (_) {
      return {}; // a corrupt list must not block syncing
    }
  }

  /// Closes the cycle of [table]. Returns true when the watermark may advance
  /// (every row applied, or the failing ones were just dead-lettered).
  Future<bool> commit(AppDatabase db, String table) async {
    final failures = _cycle.remove(table) ?? const <_Failure>[];
    final stored = await load(db);
    final prefix = '$table#';
    final previous = {
      for (final e in stored.entries)
        if (e.key.startsWith(prefix)) e.key: e.value,
    };
    stored.removeWhere((k, _) => k.startsWith(prefix));
    if (failures.isEmpty && previous.isEmpty) return true;

    final nowMs = clock().millisecondsSinceEpoch;
    var held = 0;
    for (final f in failures) {
      final key = '$prefix${f.id ?? f.globalId ?? stored.length}';
      final prev = previous[key];
      var n = (prev?['n'] as int?) ?? 0;
      var at = (prev?['at'] as int?) ?? 0;
      if (prev == null || nowMs - at >= minAttemptGap.inMilliseconds) {
        n++;
        at = nowMs;
      }
      if (n >= maxAttempts) {
        await _deadLetter(db, table, f, n);
        continue;
      }
      held++;
      stored[key] = {
        'gid': f.globalId,
        'err': f.reason,
        'n': n,
        'at': at,
      };
    }
    if (stored.length > maxEntries) {
      final byAge = stored.entries.toList()
        ..sort((a, b) =>
            ((a.value['at'] as int?) ?? 0).compareTo((b.value['at'] as int?) ?? 0));
      final drop = stored.length - maxEntries;
      for (final e in byAge.take(drop)) {
        stored.remove(e.key);
      }
      unawaited(DiagnosticLogger.log('SYNC-WARN',
          'DeltaPull retry list capped at $maxEntries; dropped $drop oldest'));
    }
    await db.setSetting(settingsKey, jsonEncode(stored));
    return held == 0;
  }

  Future<void> _deadLetter(
      AppDatabase db, String table, _Failure f, int attempts) async {
    await DiagnosticLogger.log('SYNC-DEAD-LETTER',
        'table=$table id=${f.id} reason=${f.reason} attempts=$attempts');
    try {
      var payload = jsonEncode(f.row);
      if (payload.length > _maxPayloadChars) {
        payload = payload.substring(0, _maxPayloadChars);
      }
      await db.into(db.syncConflictLog).insert(
            SyncConflictLogCompanion.insert(
              conflictTable: table,
              recordId: '${f.id ?? f.globalId ?? '?'}',
              resolution: 'dead_letter',
              clientPayload: '{}',
              serverPayload: Value(payload),
              reason: Value(
                  'Server row failed to apply $attempts times: ${f.reason}'),
              clientId: const Value(null),
            ),
          );
    } catch (e) {
      debugPrint('[DeltaPull] dead-letter record failed for $table: $e');
    }
  }
}

class _Failure {
  _Failure(Map<String, dynamic> row, Object error)
      : row = Map.of(row),
        reason = _short('$error');
  final Map<String, dynamic> row;
  final String reason;

  int? get id => row['id'] is int ? row['id'] as int : int.tryParse('${row['id']}');
  String? get globalId => row['global_id'] is String ? row['global_id'] as String : null;

  static String _short(String s) {
    final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return one.length > DeltaPullRetryLedger._maxReasonChars
        ? one.substring(0, DeltaPullRetryLedger._maxReasonChars)
        : one;
  }
}
