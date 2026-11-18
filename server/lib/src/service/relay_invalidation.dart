import 'dart:convert';

import '../db/database.dart';

/// Reasons written to `relay_queue.reason` when a pending command is voided
/// (admin_security_plan §5.3). The status stays within the existing CHECK
/// (`expired`); the reason tells the phone why.
abstract final class RelayVoidReasons {
  static const deviceRevoked = 'device_revoked';
  static const userDisabled = 'user_disabled';
  static const cancelled = 'cancelled';
}

/// Voids every still-pending (`queued` or `delivered`) command of a company,
/// optionally narrowed to one device and/or one user. Used when a device is
/// revoked/unpaired or a user is disabled, so a revoked principal can never
/// have a stale command executed later. Returns how many were voided.
Future<int> invalidatePendingCommands(
  CloudDatabase db, {
  required int companyId,
  required String reason,
  String? deviceId,
  int? userId,
  int? nowMs,
}) async {
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final rows = await db.query(
    '''UPDATE relay_queue SET status='expired', reason=@r
    WHERE company_id=@c AND status IN ('queued','delivered')
      AND (CAST(@d AS TEXT) IS NULL OR device_id=@d)
      AND (CAST(@u AS INT) IS NULL OR user_id=@u)
    RETURNING id,user_global_id,type''',
    {'r': reason, 'c': companyId, 'd': deviceId, 'u': userId},
  );
  for (final r in rows) {
    await db.query(
      "INSERT INTO audit_log(company_id,action,entity,global_id,detail,at) VALUES(@c,'admin_command_rejected','admin_command',@id,@d,@n)",
      {
        'c': companyId,
        'id': r[0],
        'd': jsonEncode({
          'type': r[2],
          'userGlobalId': r[1],
          'reason': reason,
        }),
        'n': now,
      },
    );
  }
  return rows.length;
}
