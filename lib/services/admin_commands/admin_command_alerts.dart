import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:picpos_api_client/picpos_api_client.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/warehouse_permission_codes.dart';
import '../../data/database/database.dart';

/// One remote command's outcome, as the desktop audits and announces it.
class AdminCommandRecord {
  const AdminCommandRecord({
    required this.commandId,
    required this.type,
    required this.userGlobalId,
    required this.deviceId,
    required this.fingerprint,
    required this.executed,
    this.reason,
    this.issuedAt,
    this.userVerified = false,
  });

  final String commandId;
  final String type;
  final String userGlobalId;
  final String deviceId;
  final String fingerprint;

  /// True when the command ran (`done`); false for any rejection.
  final bool executed;
  final String? reason;

  /// `iat` of the envelope (epoch ms) when it could be read.
  final int? issuedAt;

  /// True only when [userGlobalId] was proven by the signature plus the
  /// desktop's own device registry. Otherwise it is a claim made by whoever
  /// relayed the item, and it is never turned into a user row or a name
  /// (review I4).
  final bool userVerified;

  /// Rejections that point at a hostile cloud or tampering rather than at an
  /// ordinary refusal (admin_security_plan §4.4.1). Anything refused before
  /// the signature could be trusted counts: an injected unsigned or malformed
  /// item, or one naming a device the desktop never confirmed, is exactly
  /// what a compromised cloud produces (review I4).
  bool get isSecurityAlert =>
      !executed &&
      const {
        CommandRejectCodes.signatureInvalid,
        CommandRejectCodes.audienceMismatch,
        CommandRejectCodes.deviceKeyUnknown,
        CommandRejectCodes.deviceKeyUnverified,
        CommandRejectCodes.unsignedCommand,
        CommandRejectCodes.malformedCommand,
      }.contains(reason);
}

/// Audit log + desktop notification for every remote command (§4.4 items 1–2).
///
/// The audit row is written by [audit] **inside the executor's transaction**,
/// atomically with the command's result: a crash cannot leave a command that
/// ran without its row (review I4). The notification is best effort and rate
/// limited, so a flood of forged items cannot bury the real alert.
class AdminCommandAlerts {
  AdminCommandAlerts(this.db, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _now;

  static const auditExecuted = 'remote_command_executed';
  static const auditRejected = 'remote_command_rejected';
  static const auditSwitch = 'admin_remote_commands_switch';

  /// `notifications.related_entity_type` of these notifications.
  static const relatedType = 'remote_command';

  /// At most one rejection notification per device + reason in this window…
  static const notifyWindow = Duration(hours: 1);

  /// …and at most this many rejection notifications in total per window
  /// (an attacker can vary the device id of every forged item).
  static const notifyBudget = 10;

  /// Security alerts have a budget of their own, so ordinary rejections (a
  /// revoked device, the kill switch) can never use up the room for them
  /// (review N4).
  static const securityNotifyBudget = 10;

  /// Rejections that are not attributed to a verified user (anything a cloud
  /// can inject) get at most one audit row per reason in this window; the next
  /// row carries the number of those it stood in for (review N5).
  static const auditWindow = Duration(minutes: 1);

  /// While the kill switch is off the owner asked for silence: one row an hour.
  static const auditWindowDisabled = Duration(hours: 1);

  final Map<String, DateTime> _lastNotified = {};
  final List<DateTime> _recentRejections = [];
  final List<DateTime> _recentAlerts = [];
  final Map<String, DateTime> _lastAudited = {};
  final Map<String, int> _suppressed = {};

  /// Writes the audit row; throws when it cannot, so that inside the
  /// executor's transaction the command rolls back instead of running
  /// unaudited. An unverified user is never attributed: the row is written as
  /// `system` with the claim quoted in the description.
  Future<void> audit(AdminCommandRecord r) async {
    var suppressed = 0;
    if (!r.userVerified) {
      final key = r.reason ?? '';
      final window = key == CommandRejectCodes.remoteCommandsDisabled
          ? auditWindowDisabled
          : auditWindow;
      final now = _now();
      final last = _lastAudited[key];
      if (last != null && now.difference(last) < window) {
        _suppressed[key] = (_suppressed[key] ?? 0) + 1;
        return;
      }
      _lastAudited[key] = now;
      suppressed = _suppressed.remove(key) ?? 0;
    }
    final user = r.userVerified ? await _user(r.userGlobalId) : (id: null, name: '');
    final outcome = r.executed ? 'نُفِّذ' : 'رُفض';
    final parts = [
      'أمر عن بُعد $outcome: ${r.type.isEmpty ? '—' : r.type} #${r.commandId}',
      'الجهاز ${r.deviceId.isEmpty ? '—' : r.deviceId}',
      if (r.fingerprint.isNotEmpty) 'بصمة المفتاح ${r.fingerprint}',
      if (r.issuedAt != null) 'iat ${r.issuedAt}',
      if (r.reason != null && r.reason!.isNotEmpty) 'السبب ${r.reason}',
      if (!r.userVerified && r.userGlobalId.isNotEmpty) 'ادعاء غير موثَّق للمستخدم ${r.userGlobalId}',
      if (suppressed > 0) 'كُتم قبله $suppressed رفضاً مماثلاً (حدّ التدقيق)',
    ];
    await db.customStatement(
      'INSERT INTO activity_logs(user_id,user_name,action,entity_type,entity_id,description) VALUES(?,?,?,?,?,?)',
      [
        user.id,
        user.name.isEmpty ? 'system' : user.name,
        r.executed ? auditExecuted : auditRejected,
        relatedType,
        null,
        parts.join(' — '),
      ],
    );
  }

  /// Audit row for a change of the kill switch made from the local desktop UI.
  static Future<void> auditSwitchChange(AppDatabase db, {required bool enabled}) =>
      db.customStatement(
        'INSERT INTO activity_logs(user_id,user_name,action,entity_type,entity_id,description) VALUES(?,?,?,?,?,?)',
        [
          null,
          'system',
          auditSwitch,
          relatedType,
          null,
          'تغيير مفتاح أوامر الإدارة عن بُعد إلى ${enabled ? 'مفعّل' : 'معطّل'} من واجهة سطح المكتب المحلية',
        ],
      );

  Future<({int? id, String name})> _user(String globalId) async {
    if (globalId.isEmpty) return (id: null, name: '');
    final row = await db.customSelect(
      'SELECT id, display_name FROM users WHERE global_id = ?',
      variables: [Variable<String>(globalId)],
    ).getSingleOrNull();
    if (row == null) return (id: null, name: '');
    return (id: (row.data['id'] as num).toInt(), name: '${row.data['display_name'] ?? ''}');
  }

  /// Announces the outcome to the device officers. Never throws.
  Future<void> notify(AdminCommandRecord r) async {
    try {
      if (!r.executed && !_mayNotifyRejection(r)) return;
      final name = r.userVerified ? (await _user(r.userGlobalId)).name : '';
      await _notify(r, name);
    } on Exception catch (e) {
      debugPrint('[ADMIN-CMD] notification failed: $e');
    }
  }

  bool _mayNotifyRejection(AdminCommandRecord r) {
    final now = _now();
    final security = r.isSecurityAlert;
    final recent = security ? _recentAlerts : _recentRejections;
    final budget = security ? securityNotifyBudget : notifyBudget;
    recent.removeWhere((t) => now.difference(t) >= notifyWindow);
    _lastNotified.removeWhere((_, t) => now.difference(t) >= notifyWindow);
    final key = '${r.deviceId}|${r.reason}';
    if (_lastNotified.containsKey(key) || recent.length >= budget) {
      return false;
    }
    _lastNotified[key] = now;
    recent.add(now);
    return true;
  }

  Future<void> _notify(AdminCommandRecord r, String userName) async {
    final who = userName.isEmpty ? tr('مستخدم غير موثَّق') : userName;
    final String title;
    final String body;
    final String type;
    if (r.isSecurityAlert) {
      title = tr('تنبيه أمني: أمر إدارة مرفوض');
      // Only the reason: type, id and device came from an untrusted envelope
      // and must not put cloud-chosen text into a security alert (review N5).
      body = tr(
        'رُفض أمر إدارة بسبب {reason}؛ قد يدل على عبث بالسحابة. راجع سجل التدقيق.',
        {'reason': '${r.reason}'},
      );
      type = 'security';
    } else if (r.executed) {
      title = tr('اعتماد من الهاتف');
      body = tr(
        'اعتمد {user} من الهاتف {device}: {type} #{id}',
        {'user': who, 'device': r.deviceId, 'type': r.type, 'id': r.commandId},
      );
      type = 'info';
    } else {
      title = tr('أمر إدارة مرفوض');
      body = tr(
        'رُفض أمر {user} من الهاتف {device}: {type} #{id} — {reason}',
        {'user': who, 'device': r.deviceId, 'type': r.type, 'id': r.commandId, 'reason': '${r.reason}'},
      );
      type = 'warning';
    }
    for (final userId in await _recipients()) {
      await db.into(db.notifications).insert(
        NotificationsCompanion.insert(
          userId: userId,
          title: title,
          body: body,
          type: Value(type),
          relatedEntityType: const Value(relatedType),
        ),
      );
    }
  }

  /// Active desktop users who may manage linked devices.
  Future<List<int>> _recipients() async {
    final rows = await db.customSelect(
      'SELECT id FROM users WHERE deleted_at IS NULL AND is_active = ${db.sqlBool(true)}',
    ).get();
    final ids = <int>[];
    for (final row in rows) {
      final id = (row.data['id'] as num).toInt();
      if (await db.userHasPermission(id, WarehousePermissionCodes.devicesPairManage)) ids.add(id);
    }
    return ids;
  }
}
