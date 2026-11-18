import 'dart:convert';

import '../../data/database/database.dart';

/// Retention of the `remote_commands` ledger (admin_security_plan §5.4.5).
///
/// A row is the only thing that makes a replay return the stored result
/// instead of running twice, so it must outlive the command: it is deleted
/// only after `exp + 1 day`, when the executor's own expiry check rejects any
/// replay anyway. Rows that are still `executing`, or whose envelope cannot
/// be read, are never touched.
abstract final class AdminCommandRetention {
  static const grace = Duration(days: 1);

  /// Deletes ledger rows past their retention; returns how many.
  static Future<int> purge(AppDatabase db, DateTime now) async {
    final rows = await db.customSelect(
      "SELECT command_id, payload_json FROM remote_commands WHERE status <> 'executing'",
    ).get();
    final cutoff = now.millisecondsSinceEpoch;
    var removed = 0;
    for (final row in rows) {
      final exp = _expiry('${row.data['payload_json']}');
      if (exp == null || cutoff <= exp + grace.inMilliseconds) continue;
      await db.customStatement('DELETE FROM remote_commands WHERE command_id = ?', ['${row.data['command_id']}']);
      removed++;
    }
    return removed;
  }

  static int? _expiry(String payload) {
    try {
      final decoded = jsonDecode(payload);
      final envelope = decoded is Map ? decoded['envelope'] : null;
      final exp = envelope is Map ? envelope['exp'] : null;
      return exp is int ? exp : null;
    } on FormatException {
      return null;
    }
  }
}
