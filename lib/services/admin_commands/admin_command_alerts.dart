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

  /// Rejections that point at a hostile cloud or tampering rather than at an
  /// ordinary refusal (admin_security_plan §4.4.1).
  bool get isSecurityAlert =>
      !executed &&
      const {
        CommandRejectCodes.signatureInvalid,
        CommandRejectCodes.audienceMismatch,
        CommandRejectCodes.deviceKeyUnknown,
      }.contains(reason);
}

/// Audit log + desktop notification for every remote command (§4.4 items 1–2).
/// Best effort on purpose: a failure here must never change a command's
/// result or leave it unrecorded in the ledger.
class AdminCommandAlerts {
  AdminCommandAlerts(this.db);

  final AppDatabase db;

  static const auditExecuted = 'remote_command_executed';
  static const auditRejected = 'remote_command_rejected';

  /// `notifications.related_entity_type` of these notifications.
  static const relatedType = 'remote_command';

  Future<void> record(AdminCommandRecord r) async {
    try {
      final user = await _user(r.userGlobalId);
      await _audit(r, user);
      await _notify(r, user);
    } on Exception catch (e) {
      debugPrint('[ADMIN-CMD] audit/notification failed: $e');
    }
  }

  Future<({int? id, String name})> _user(String globalId) async {
    if (globalId.isEmpty) return (id: null, name: '');
    final row = await db.customSelect(
      'SELECT id, display_name FROM users WHERE global_id = ?',
      variables: [Variable<String>(globalId)],
    ).getSingleOrNull();
    if (row == null) return (id: null, name: '');
    return (id: (row.data['id'] as num).toInt(), name: '${row.data['display_name'] ?? ''}');
  }

  Future<void> _audit(AdminCommandRecord r, ({int? id, String name}) user) async {
    final outcome = r.executed ? 'نُفِّذ' : 'رُفض';
    final parts = [
      'أمر عن بُعد $outcome: ${r.type.isEmpty ? '—' : r.type} #${r.commandId}',
      'الجهاز ${r.deviceId.isEmpty ? '—' : r.deviceId}',
      if (r.fingerprint.isNotEmpty) 'بصمة المفتاح ${r.fingerprint}',
      if (r.issuedAt != null) 'iat ${r.issuedAt}',
      if (r.reason != null && r.reason!.isNotEmpty) 'السبب ${r.reason}',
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

  Future<void> _notify(AdminCommandRecord r, ({int? id, String name}) user) async {
    final who = user.name.isEmpty ? r.userGlobalId : user.name;
    final String title;
    final String body;
    final String type;
    if (r.isSecurityAlert) {
      title = tr('تنبيه أمني: أمر إدارة مرفوض');
      body = tr(
        'رُفض أمر {type} #{id} من الهاتف {device} بسبب {reason}؛ قد يدل على عبث بالسحابة.',
        {'type': r.type, 'id': r.commandId, 'device': r.deviceId, 'reason': '${r.reason}'},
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
