import 'dart:convert';

import '../db/database.dart';
import '../security.dart';
import 'admin_service.dart';
import 'desktop_service.dart';
import 'errors.dart';

class AdminCommands {
  AdminCommands(this.db, this.admin);
  final CloudDatabase db;
  final AdminService admin;
  int get _now => DateTime.now().millisecondsSinceEpoch;

  static const commandPermissions = <String, String>{
    'approve.sales_return_draft': 'sales_return_approve',
    'reject.sales_return_draft': 'sales_return_approve',
    'approve.purchase_return_draft': 'purchases_return_approve',
    'reject.purchase_return_draft': 'purchases_return_approve',
    'leave.approve': 'hr_leave_approve',
    'leave.reject': 'hr_leave_approve',
    'payroll.approve': 'hr_payroll_approve',
    'payroll.reject': 'hr_payroll_approve',
    'journal.approve': 'approve_journal',
    'journal.reject': 'approve_journal',
  };

  Future<Map<String, Object?>> create(
    AdminContext device,
    AdminUser user,
    Map<String, Object?> body,
  ) async {
    final id = body['commandId'], type = body['type'], params = body['params'];
    final expected = body['expectedVersion'];
    if (id is! String ||
        !RegExp(r'^[0-9a-fA-F-]{8,64}$').hasMatch(id) ||
        type is! String ||
        !commandPermissions.containsKey(type) ||
        params is! Map ||
        (expected != null && expected is! String))
      throw ApiError(400, 'invalid_command');
    final p = params.cast<String, Object?>();
    final requiredParam = switch (type) {
      'approve.sales_return_draft' ||
      'reject.sales_return_draft' ||
      'approve.purchase_return_draft' ||
      'reject.purchase_return_draft' => 'draftId',
      'leave.approve' || 'leave.reject' => 'requestId',
      'payroll.approve' || 'payroll.reject' => 'runId',
      _ => 'entryId',
    };
    final resourceId = p[requiredParam];
    if (!((resourceId is int && resourceId > 0) ||
        (resourceId is String && resourceId.trim().isNotEmpty))) {
      throw ApiError(400, 'invalid_command_params');
    }
    final rejecting = type.startsWith('reject.') || type.endsWith('.reject');
    final reason = p['reason'];
    if (rejecting && (reason is! String || reason.trim().isEmpty))
      throw ApiError(400, 'reject_reason_required');
    final permission = commandPermissions[type]!;
    if (!user.has(permission)) {
      await _audit(
        device,
        user,
        'admin_command_rejected',
        id,
        type,
        'permission_denied',
      );
      throw ApiError(403, 'permission_denied');
    }
    final branch = p['branchId'];
    if (branch != null && branch is! int) throw ApiError(400, 'invalid_branch');
    if (!user.allBranches &&
        (branch is! int || !user.branchScope.contains(branch))) {
      await _audit(
        device,
        user,
        'admin_command_rejected',
        id,
        type,
        'branch_scope',
      );
      throw ApiError(403, 'branch_scope_denied');
    }
    final normalized = _canonical({
      'type': type,
      'params': p,
      'expectedVersion': expected,
    });
    final hash = sha256Hex(normalized);
    final expiry = _now + const Duration(days: 7).inMilliseconds;
    final outcome = await db.tx((s) async {
      final inserted = await db.q(
        s,
        '''INSERT INTO relay_queue
        (id,company_id,kind,type,params,payload_hash,user_id,user_global_id,device_id,status,expected_version,created_at,expires_at)
        VALUES (@id,@c,'command',@t,CAST(@p AS JSONB),@h,@u,@g,@d,'queued',@v,@n,@x)
        ON CONFLICT DO NOTHING RETURNING id''',
        {
          'id': id,
          'c': device.companyId,
          't': type,
          'p': jsonEncode(p),
          'h': hash,
          'u': user.id,
          'g': user.globalId,
          'd': device.deviceId,
          'v': expected,
          'n': _now,
          'x': expiry,
        },
      );
      if (inserted.isNotEmpty) {
        await _audit(
          device,
          user,
          'admin_command_created',
          id,
          type,
          rejecting ? 'reject:${(reason as String).trim()}' : null,
          session: s,
        );
      }
      final rows = await db.q(
        s,
        'SELECT * FROM relay_queue WHERE company_id=@c AND id=@id',
        {'c': device.companyId, 'id': id},
      );
      if (rows.isEmpty) return <String, Object?>{'_conflict': true};
      final row = rows.first.toColumnMap();
      if (row['user_id'] != user.id ||
          row['device_id'] != device.deviceId ||
          row['payload_hash'] != hash) {
        return <String, Object?>{'_conflict': true};
      }
      return _jsonRow(row);
    });
    if (outcome['_conflict'] == true) {
      await _audit(
        device,
        user,
        'admin_command_rejected',
        id,
        type,
        'command_id_conflict',
      );
      throw ApiError(409, 'command_id_conflict');
    }
    return outcome;
  }

  Future<Map<String, Object?>> status(
    AdminContext d,
    AdminUser u,
    String id,
  ) async {
    await _expire(d.companyId);
    final rows = await db.query(
      'SELECT * FROM relay_queue WHERE company_id=@c AND id=@id AND user_id=@u AND device_id=@d',
      {'c': d.companyId, 'id': id, 'u': u.id, 'd': d.deviceId},
    );
    if (rows.isEmpty) throw ApiError(404, 'command_not_found');
    return _jsonRow(rows.first.toColumnMap());
  }

  Future<List<Map<String, Object?>>> next(
    DesktopContext d, {
    int waitMs = 0,
    int max = 20,
  }) async {
    final until = DateTime.now().add(
      Duration(milliseconds: waitMs.clamp(0, 25000)),
    );
    while (true) {
      await _expire(d.companyId);
      final rows = await db.tx((s) async {
        final r = await db.q(
          s,
          '''SELECT * FROM relay_queue WHERE company_id=@c AND expires_at>@n
          AND (status='queued' OR (status='delivered' AND delivered_at<@redeliver))
          ORDER BY created_at LIMIT @m FOR UPDATE SKIP LOCKED''',
          {
            'c': d.companyId,
            'n': _now,
            'redeliver': _now - const Duration(minutes: 2).inMilliseconds,
            'm': max.clamp(1, 20),
          },
        );
        for (final row in r) {
          await db.q(
            s,
            "UPDATE relay_queue SET status='delivered', delivered_at=@n WHERE company_id=@c AND id=@id",
            {'n': _now, 'c': d.companyId, 'id': row[0]},
          );
        }
        return r;
      });
      if (rows.isNotEmpty)
        return [for (final row in rows) _relayJson(row.toColumnMap())];
      if (DateTime.now().isAfter(until)) return [];
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<List<Map<String, Object?>>> results(
    DesktopContext d,
    Object? raw,
  ) async {
    if (raw is! List || raw.length > 100)
      throw ApiError(400, 'invalid_results');
    final out = <Map<String, Object?>>[];
    for (final item in raw) {
      if (item is! Map) {
        out.add({'status': 'invalid'});
        continue;
      }
      final m = item.cast<String, Object?>();
      final id = m['id'], status = m['status'];
      if (id is! String ||
          (status != 'done' && status != 'rejected') ||
          (m['payload'] != null && m['payload'] is! Map)) {
        out.add({'id': id, 'status': 'invalid'});
        continue;
      }
      final rows = await db.query(
        '''UPDATE relay_queue SET status=@s, result=CAST(@r AS JSONB), reason=@reason
        WHERE company_id=@c AND id=@id AND status IN ('queued','delivered') AND expires_at>@n RETURNING *''',
        {
          's': status,
          'r': jsonEncode(m['payload'] ?? {}),
          'reason': m['reason']?.toString(),
          'c': d.companyId,
          'id': id,
          'n': _now,
        },
      );
      if (rows.isEmpty) {
        final exists = await db.query(
          'SELECT status,user_id,user_global_id,type,params FROM relay_queue WHERE company_id=@c AND id=@id',
          {'c': d.companyId, 'id': id},
        );
        if (exists.isEmpty) {
          out.add({'id': id, 'status': 'unknown'});
          continue;
        }
        if (!['done', 'rejected', 'expired'].contains(exists.first[0])) {
          out.add({'id': id, 'status': 'unknown'});
          continue;
        }
        out.add({'id': id, 'status': 'already_final'});
        continue;
      }
      final row = rows.first.toColumnMap();
      final reason = status == 'rejected'
          ? (m['reason'] is String && (m['reason'] as String).trim().isNotEmpty
                ? (m['reason'] as String).trim()
                : 'executor_rejected')
          : null;
      if (status == 'rejected')
        await db.query(
          "UPDATE relay_queue SET reason=@r WHERE company_id=@c AND id=@id",
          {'r': reason, 'c': d.companyId, 'id': id},
        );
      await db.query(
        '''INSERT INTO audit_log(company_id,action,entity,global_id,ip,detail,at)
        VALUES(@c,@a,'admin_command',@id,@ip,@detail,@n)''',
        {
          'c': d.companyId,
          'a': status == 'done'
              ? 'admin_command_executed'
              : 'admin_command_rejected',
          'id': id,
          'ip': d.ip,
          'detail': jsonEncode({
            'type': row['type'],
            'userGlobalId': row['user_global_id'],
            'reason': reason,
          }),
          'n': _now,
        },
      );
      out.add({'id': id, 'status': 'recorded'});
    }
    return out;
  }

  Future<void> _expire(int c) async {
    final rows = await db.query(
      "UPDATE relay_queue SET status='expired', reason='expired' WHERE company_id=@c AND expires_at<=@n AND status IN ('queued','delivered') RETURNING id,user_id,user_global_id,type",
      {'c': c, 'n': _now},
    );
    for (final r in rows) {
      await db.query(
        "INSERT INTO audit_log(company_id,action,entity,global_id,detail,at) VALUES(@c,'admin_command_rejected','admin_command',@id,@d,@n)",
        {
          'c': c,
          'id': r[0],
          'd': jsonEncode({
            'type': r[3],
            'userGlobalId': r[2],
            'reason': 'expired',
          }),
          'n': _now,
        },
      );
    }
  }

  Future<void> _audit(
    AdminContext d,
    AdminUser u,
    String action,
    String id,
    String type,
    String? detail, {
    dynamic session,
  }) async {
    final sql =
        '''INSERT INTO audit_log(company_id,device_pk,action,entity,global_id,ip,detail,at)
      VALUES(@c,@dp,@a,'admin_command',@id,@ip,@dt,@n)''';
    final p = {
      'c': d.companyId,
      'dp': d.devicePk,
      'a': action,
      'id': id,
      'ip': d.ip,
      'dt': jsonEncode({
        'type': type,
        'userGlobalId': u.globalId,
        'detail': detail,
      }),
      'n': _now,
    };
    if (session == null) {
      await db.query(sql, p);
    } else {
      await db.q(session, sql, p);
    }
  }

  Map<String, Object?> _jsonRow(Map<String, dynamic> m) => {
    'id': m['id'],
    'status': m['status'],
    if (m['result'] != null)
      'result': m['result'] is String ? jsonDecode(m['result']) : m['result'],
    if (m['reason'] != null) 'reason': m['reason'],
    'expiresAt': DateTime.fromMillisecondsSinceEpoch(
      m['expires_at'] as int,
      isUtc: true,
    ).toIso8601String(),
  };
  Map<String, Object?> _relayJson(Map<String, dynamic> m) => {
    'id': m['id'],
    'kind': m['kind'],
    'type': m['type'],
    'params': m['params'] is String ? jsonDecode(m['params']) : m['params'],
    'user': {'globalId': m['user_global_id']},
    'deviceId': m['device_id'],
    'createdAt': DateTime.fromMillisecondsSinceEpoch(
      m['created_at'] as int,
      isUtc: true,
    ).toIso8601String(),
    'expiresAt': DateTime.fromMillisecondsSinceEpoch(
      m['expires_at'] as int,
      isUtc: true,
    ).toIso8601String(),
    if (m['expected_version'] != null) 'expectedVersion': m['expected_version'],
  };
  static String _canonical(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((x) => '$x').toList()..sort();
      return '{${keys.map((k) => '${jsonEncode(k)}:${_canonical(v[k])}').join(',')}}';
    }
    if (v is List) return '[${v.map(_canonical).join(',')}]';
    return jsonEncode(v);
  }
}
