import 'dart:convert';

import '../db/database.dart';
import '../security.dart';
import 'admin_service.dart';
import 'desktop_service.dart';
import 'errors.dart';
import 'relay_invalidation.dart';
import 'package:picpos_permissions/picpos_permissions.dart';

/// Cloud side of the signed admin commands (admin_security_plan §5, S4).
///
/// The phone signs a command envelope with its device key; the cloud is only
/// an untrusted relay: it cannot verify the Ed25519 signature (no library, by
/// design) and does only cheap *structural* early checks, then stores the
/// `{envelope, sig}` verbatim and relays it unchanged. The office desktop is
/// the final judge of signature, audience, expiry and replay.
class AdminCommands {
  AdminCommands(this.db, this.admin, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final CloudDatabase db;
  final AdminService admin;
  final DateTime Function() _clock;
  int get _now => _clock().millisecondsSinceEpoch;

  /// Same constants as `CommandEnvelopeLimits` in picpos_api_client (the
  /// server does not depend on that package).
  static const validity = Duration(days: 7);
  static const pinWindow = Duration(minutes: 5);
  static const cloudPastSkew = Duration(minutes: 10);
  static const cloudFutureSkew = Duration(minutes: 2);

  static const commandPermissions = <String, String>{
    'approve.sales_return_draft': Perm.salesReturnApprove,
    'reject.sales_return_draft': Perm.salesReturnApprove,
    'approve.purchase_return_draft': Perm.purchasesReturnApprove,
    'reject.purchase_return_draft': Perm.purchasesReturnApprove,
    'leave.approve': Perm.hrLeaveApprove,
    'leave.reject': Perm.hrLeaveApprove,
    'payroll.approve': Perm.hrPayrollApprove,
    'payroll.reject': Perm.hrPayrollApprove,
    'journal.approve': Perm.accountingJournalApprove,
    'journal.reject': Perm.accountingJournalApprove,
  };

  static const _envelopeFields = {
    'ctx', 'v', 'aud', 'did', 'uid', 'id', 'type', 'params', 'ev', 'iat', //
    'exp', 'pinAt',
  };
  static final _idRe = RegExp(r'^[0-9a-f]{32}$');

  /// Accepts `{envelope, sig}` (POST /manage/commands). Anything else - the
  /// old unsigned `{commandId,type,params}` body included - is refused with
  /// 400 `unsigned_command`.
  Future<Map<String, Object?>> create(
    AdminContext device,
    AdminUser user,
    Map<String, Object?> body,
  ) async {
    final rawEnv = body['envelope'], rawSig = body['sig'];
    if (rawEnv == null || rawSig is! String || rawSig.isEmpty) {
      throw ApiError(400, 'unsigned_command');
    }
    final env = _parseEnvelope(rawEnv, rawSig);
    final id = env.id, type = env.type, p = env.params, expected = env.ev;
    if (env.deviceId != device.deviceId) {
      throw ApiError(403, 'device_mismatch');
    }
    if (env.userId != user.globalId) throw ApiError(403, 'user_mismatch');

    final hash = sha256Hex(
      _canonical({'envelope': env.raw, 'sig': rawSig}),
    );

    // A retry with the very same bytes returns the stored state without any
    // time/PIN re-check (§5.3); other bytes under the same id are a conflict.
    await _expire(device.companyId);
    final existing = await db.query(
      'SELECT user_id,device_id,payload_hash FROM relay_queue WHERE company_id=@c AND id=@id',
      {'c': device.companyId, 'id': id},
    );
    if (existing.isNotEmpty) {
      final e = existing.first.toColumnMap();
      if (e['user_id'] == user.id &&
          e['device_id'] == device.deviceId &&
          e['payload_hash'] == hash) {
        return status(device, user, id);
      }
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

    if (!commandPermissions.containsKey(type)) {
      throw ApiError(400, 'invalid_command');
    }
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
    if (rejecting && (reason is! String || reason.trim().isEmpty)) {
      throw ApiError(400, 'reject_reason_required');
    }
    final permission = commandPermissions[type]!;
    if (!user.canExecute(permission)) {
      // DEFECT-306: المنحُ المشروط (`cond:`) يحتاج موافقةَ مدير وقتَ التنفيذ ولا
      // آلية موافقة عن بعد بعد ⇒ `approval_required`؛ بلا منحٍ ⇒ `permission_denied`.
      final reason = user.has(permission) ? 'approval_required' : 'permission_denied';
      await _audit(
        device,
        user,
        'admin_command_rejected',
        id,
        type,
        reason,
      );
      throw ApiError(403, reason);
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

    // §5.3 admission of a NEW command.
    final now = _now;
    final String? admission;
    if (env.exp - env.iat != validity.inMilliseconds) {
      admission = 'invalid_expiry';
    } else if (env.iat < now - cloudPastSkew.inMilliseconds ||
        env.iat > now + cloudFutureSkew.inMilliseconds) {
      admission = 'clock_skew';
    } else if (env.iat - env.pinAt < 0 ||
        env.iat - env.pinAt > pinWindow.inMilliseconds) {
      admission = 'pin_required';
    } else {
      admission = null;
    }
    if (admission != null) {
      await _audit(
        device,
        user,
        'admin_command_rejected',
        id,
        type,
        admission,
      );
      throw ApiError(400, admission);
    }
    // The cloud never keeps a command longer than 7 days from receipt, even
    // if the (signed) `exp` is later.
    final expiry = env.exp < now + validity.inMilliseconds
        ? env.exp
        : now + validity.inMilliseconds;

    final outcome = await db.tx((s) async {
      final inserted = await db.q(
        s,
        '''INSERT INTO relay_queue
        (id,company_id,kind,type,params,payload_hash,user_id,user_global_id,device_id,status,expected_version,created_at,expires_at,envelope,signature,iat)
        VALUES (@id,@c,'command',@t,CAST(@p AS JSONB),@h,@u,@g,@d,'queued',@v,@n,@x,CAST(@e AS JSONB),@sig,@iat)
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
          'v': expected == null ? null : '$expected',
          'n': now,
          'x': expiry,
          'e': jsonEncode(env.raw),
          'sig': rawSig,
          'iat': env.iat,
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

  /// Cancels the caller's own still-`queued` command (§5.3). Stored as
  /// `status=expired, reason=cancelled` (no CHECK change). Idempotent; a
  /// command already delivered to the desktop can no longer be cancelled
  /// from here (409 `command_not_cancellable`).
  Future<Map<String, Object?>> cancel(
    AdminContext d,
    AdminUser u,
    String id,
  ) async {
    await _expire(d.companyId);
    final done = await db.query(
      '''UPDATE relay_queue SET status='expired', reason=@r
      WHERE company_id=@c AND id=@id AND user_id=@u AND device_id=@d AND status='queued' RETURNING *''',
      {
        'r': RelayVoidReasons.cancelled,
        'c': d.companyId,
        'id': id,
        'u': u.id,
        'd': d.deviceId,
      },
    );
    if (done.isNotEmpty) {
      final row = done.first.toColumnMap();
      await _audit(d, u, 'admin_command_cancelled', id, '${row['type']}', null);
      return _jsonRow(row);
    }
    final rows = await db.query(
      'SELECT * FROM relay_queue WHERE company_id=@c AND id=@id AND user_id=@u AND device_id=@d',
      {'c': d.companyId, 'id': id, 'u': u.id, 'd': d.deviceId},
    );
    if (rows.isEmpty) throw ApiError(404, 'command_not_found');
    final row = rows.first.toColumnMap();
    if (row['status'] == 'expired' &&
        row['reason'] == RelayVoidReasons.cancelled) {
      return _jsonRow(row);
    }
    throw ApiError(409, 'command_not_cancellable');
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

  /// Server-enforced page size ceiling of [history].
  static const historyMaxLimit = 50;

  /// Keys of `params` that identify the target record; everything else the
  /// phone signed (a rejection `reason`, free text, unknown keys) stays in the
  /// cloud and never goes back out.
  static const historyParamKeys = [
    'draftId', 'requestId', 'runId', 'entryId', 'branchId', //
  ];
  static const _historyTextMax = 200;

  /// The caller's own command history (design admin_tabs §5.2 O-A): only rows
  /// of this company AND this user AND this device (index
  /// `relay_queue_requester_idx`), newest first. [limit] is capped at
  /// [historyMaxLimit]; [before] is a `created_at` (epoch ms) cursor.
  Future<Map<String, Object?>> history(
    AdminContext d,
    AdminUser u, {
    int limit = historyMaxLimit,
    int? before,
  }) async {
    await _expire(d.companyId);
    final take = limit < historyMaxLimit ? limit : historyMaxLimit;
    final rows = await db.query(
      '''SELECT id,type,params,status,created_at,delivered_at,reason,result
      FROM relay_queue
      WHERE company_id=@c AND user_id=@u AND device_id=@d
      ${before == null ? '' : 'AND created_at<@b'}
      ORDER BY created_at DESC, id DESC LIMIT @l''',
      {
        'c': d.companyId,
        'u': u.id,
        'd': d.deviceId,
        'b': ?before,
        'l': take + 1,
      },
    );
    final page = rows.take(take).map((r) => r.toColumnMap()).toList();
    return {
      'commands': [for (final m in page) _historyJson(m)],
      'hasMore': rows.length > take,
      'serverTime': _now,
    };
  }

  Map<String, Object?> _historyJson(Map<String, dynamic> m) {
    Object? json(Object? v) => v is String ? jsonDecode(v) : v;
    final params = json(m['params']);
    final result = json(m['result']);
    final summary = result is Map && _historyScalar(result['id']) != null
        ? {'id': _historyScalar(result['id'])}
        : null;
    final reason = m['reason'];
    return {
      'id': m['id'],
      'type': m['type'],
      'params': {
        if (params is Map)
          for (final k in historyParamKeys)
            if (_historyScalar(params[k]) != null) k: _historyScalar(params[k]),
      },
      'status': m['status'],
      'created_at': m['created_at'],
      if (m['delivered_at'] != null) 'delivered_at': m['delivered_at'],
      if (reason is String && reason.isNotEmpty)
        'reason': reason.length > _historyTextMax
            ? reason.substring(0, _historyTextMax)
            : reason,
      'result': ?summary,
    };
  }

  /// An int or a short string; anything else (maps, lists, long text) is not a
  /// record reference and is dropped.
  static Object? _historyScalar(Object? v) =>
      v is int || (v is String && v.isNotEmpty && v.length <= 64) ? v : null;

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
      if (rows.isNotEmpty) {
        return [for (final row in rows) _relayJson(row.toColumnMap())];
      }
      if (DateTime.now().isAfter(until)) return [];
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<List<Map<String, Object?>>> results(
    DesktopContext d,
    Object? raw,
  ) async {
    if (raw is! List || raw.length > 100) {
      throw ApiError(400, 'invalid_results');
    }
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
      if (status == 'rejected') {
        await db.query(
          "UPDATE relay_queue SET reason=@r WHERE company_id=@c AND id=@id",
          {'r': reason, 'c': d.companyId, 'id': id},
        );
      }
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

  /// Status as the phone sees it. [serverTime] is explicit so the phone can
  /// correct its clock for `iat` (§5.2); the shelf `Date` header is not relied on.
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
    'serverTime': _now,
  };

  /// Item relayed to the desktop. The signed `envelope` + `sig` are passed
  /// through exactly as stored (JSON-equal to what the phone signed); the
  /// desktop must take `type`/`params`/`ev`/`uid` from the envelope ONLY. The
  /// flat legacy fields remain for rows created before this migration.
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
    if (m['envelope'] != null)
      'envelope': m['envelope'] is String
          ? jsonDecode(m['envelope'])
          : m['envelope'],
    if (m['signature'] != null) 'sig': m['signature'],
  };

  /// Structural (never cryptographic) validation of a received envelope.
  static _Envelope _parseEnvelope(Object? rawEnv, String sig) {
    ApiError bad() => ApiError(400, 'malformed_command');
    if (!sig.startsWith('ed25519:')) throw bad();
    try {
      if (base64.decode(sig.substring(8)).length != 64) throw bad();
    } on FormatException {
      throw bad();
    }
    if (rawEnv is! Map) throw bad();
    final m = <String, Object?>{};
    for (final e in rawEnv.entries) {
      if (e.key is! String || !_envelopeFields.contains(e.key)) throw bad();
      m[e.key as String] = e.value;
    }
    if (m.length != _envelopeFields.length) throw bad();
    if (m['ctx'] != 'picpos.admin.cmd.v1' || m['v'] != 1) throw bad();
    String str(String k) {
      final v = m[k];
      if (v is! String || v.isEmpty) throw bad();
      return v;
    }

    int integer(String k) {
      final v = m[k];
      if (v is! int) throw bad();
      return v;
    }

    final id = str('id');
    if (!_idRe.hasMatch(id)) throw bad();
    final params = m['params'];
    if (params is! Map || !_plainJson(params)) throw bad();
    final ev = m['ev'];
    if (ev != null && ev is! String && ev is! int) throw bad();
    str('aud');
    return _Envelope(
      raw: m,
      id: id,
      deviceId: str('did'),
      userId: str('uid'),
      type: str('type'),
      params: params.cast<String, Object?>(),
      ev: ev,
      iat: integer('iat'),
      exp: integer('exp'),
      pinAt: integer('pinAt'),
    );
  }

  /// Plain JSON only: null/bool/int/String/List/String-keyed Map (no doubles,
  /// matching the client's canonical JSON).
  static bool _plainJson(Object? v) => switch (v) {
    null || bool() || int() || String() => true,
    List<Object?> l => l.every(_plainJson),
    Map<Object?, Object?> m => m.entries.every(
      (e) => e.key is String && _plainJson(e.value),
    ),
    _ => false,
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

class _Envelope {
  _Envelope({
    required this.raw,
    required this.id,
    required this.deviceId,
    required this.userId,
    required this.type,
    required this.params,
    required this.ev,
    required this.iat,
    required this.exp,
    required this.pinAt,
  });
  final Map<String, Object?> raw;
  final String id, deviceId, userId, type;
  final Map<String, Object?> params;
  final Object? ev;
  final int iat, exp, pinAt;
}
