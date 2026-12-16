import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../service/admin_service.dart';
import '../service/admin_commands.dart';
import '../service/desktop_service.dart';
import '../service/errors.dart';
import 'body_limit.dart';

/// M-1 routes of «PicPos إدارة» (ARCHITECTURE-M §2.2/§2.3, read-only part):
/// `/desktop/link/signing-key`, `/desktop/users`, `/desktop/snapshots`,
/// `/desktop/admin-pairing-codes`, `/desktop/admin-devices` and
/// `/manage/pair|login|snapshots`.
void mountAdminRoutes(
  Router r, {
  required AdminService admin,
  required Future<DesktopContext> Function(Request) desktop,
}) {
  final commands = AdminCommands(admin.db, admin);
  Future<AdminContext> device(Request req, {bool allowRevoked = false}) {
    final authz = req.headers['authorization'] ?? '';
    final bearer = authz.startsWith('Bearer ')
        ? authz.substring(7).trim()
        : null;
    return admin.authenticateDevice(
      bearer,
      req.headers['x-device-id'],
      ip: _ip(req),
      allowRevoked: allowRevoked,
    );
  }

  // ── desktop ──
  r.post('/desktop/link/signing-key', (Request req) async {
    final d = await desktop(req);
    await admin.setSigningKey(d, await _body(req));
    return Response(204);
  });
  r.post('/desktop/link/rotate-signing-key', (Request req) async {
    final d = await desktop(req);
    return _json(200, {
      'revokedDevices': await admin.rotateSigningKey(d, await _body(req)),
    });
  });
  r.post('/desktop/admin-devices/revoke-all', (Request req) async {
    final d = await desktop(req);
    return _json(200, {'revokedDevices': await admin.revokeAllDevices(d)});
  });
  r.post('/desktop/users', (Request req) async {
    final d = await desktop(req);
    return _json(200, await admin.upsertUsers(d, (await _body(req))['users']));
  });
  r.post('/desktop/snapshots', (Request req) async {
    final d = await desktop(req);
    return _json(
      200,
      await admin.storeSnapshots(d, (await _body(req))['items']),
    );
  });
  r.post('/desktop/admin-pairing-codes', (Request req) async {
    final d = await desktop(req);
    final gid = (await _body(req))['userGlobalId'];
    if (gid is! String || gid.isEmpty)
      throw ApiError(400, 'user_global_id_required');
    final res = await admin.issuePairingCode(d, gid);
    return _json(201, {'code': res.code, 'expiresAt': res.expiresAt});
  });
  r.get('/desktop/admin-devices', (Request req) async {
    final d = await desktop(req);
    return _json(200, {'devices': await admin.listDevices(d)});
  });
  r.post('/desktop/admin-devices/<deviceId>/revoke', (
    Request req,
    String deviceId,
  ) async {
    final d = await desktop(req);
    await admin.revokeDevice(d, deviceId);
    return _json(200, {'revoked': deviceId});
  });

  // ── «PicPos إدارة» ──
  r.post('/manage/pair', (Request req) async {
    final b = await _body(req);
    return _json(
      200,
      await admin.pair(
        code: '${b['code'] ?? ''}',
        deviceId: '${b['deviceId'] ?? ''}',
        deviceName: b['deviceName'] as String?,
        appVersion: b['appVersion'] as String?,
        devicePublicKey: b['devicePublicKey'],
        bindProof: b['bindProof'],
        ip: _ip(req),
      ),
    );
  });
  r.post('/manage/login', (Request req) async {
    final a = await device(req);
    final b = await _body(req);
    return _json(
      200,
      await admin.login(a, '${b['username'] ?? ''}', '${b['password'] ?? ''}'),
    );
  });
  r.post('/manage/logout', (Request req) async {
    final a = await device(req);
    final token = req.headers['x-session-token'];
    await admin.requireSession(a, token);
    await admin.logout(a, token);
    return Response(204);
  });
  r.post('/manage/unpair', (Request req) async {
    await admin.unpairDevice(await device(req, allowRevoked: true));
    return Response(204);
  });
  r.get('/manage/snapshots', (Request req) async {
    final a = await device(req);
    final u = await admin.requireSession(a, req.headers['x-session-token']);
    final q = req.url.queryParameters;
    final kinds = q['kinds']
        ?.split(',')
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toList();
    final history = q['history'] == '1';
    // branch=all (the all scope) is accepted for the daily history only.
    final allScope = history && q['branch'] == 'all';
    final branch = q['branch'] == null || q['branch']!.isEmpty || allScope
        ? null
        : int.tryParse(q['branch']!);
    if (q['branch'] != null && q['branch']!.isNotEmpty && !allScope && branch == null)
      throw ApiError(400, 'invalid_branch');
    return _json(
      200,
      await admin.snapshots(a, u, kinds: kinds, branch: branch, history: history, allScope: allScope),
    );
  });
  r.post('/manage/commands', (Request req) async {
    final a = await device(req);
    final u = await admin.requireSession(a, req.headers['x-session-token']);
    return _json(202, await commands.create(a, u, await _body(req)));
  });
  r.get('/manage/commands', (Request req) async {
    final a = await device(req);
    final u = await admin.requireSession(a, req.headers['x-session-token']);
    final q = req.url.queryParameters;
    // Absent ⇒ default page; present but not a positive integer ⇒ 400. The
    // ceiling itself is enforced inside [AdminCommands.history].
    final limit = q['limit'] == null ? null : int.tryParse(q['limit']!);
    if (q['limit'] != null && (limit == null || limit < 1)) {
      throw ApiError(400, 'invalid_limit');
    }
    final before = q['before'] == null ? null : int.tryParse(q['before']!);
    if (q['before'] != null && (before == null || before < 0)) {
      throw ApiError(400, 'invalid_before');
    }
    return _json(
      200,
      await commands.history(
        a,
        u,
        limit: limit ?? AdminCommands.historyMaxLimit,
        before: before,
      ),
    );
  });
  r.get('/manage/commands/<id>', (Request req, String id) async {
    final a = await device(req);
    final u = await admin.requireSession(a, req.headers['x-session-token']);
    return _json(200, await commands.status(a, u, id));
  });
  r.post('/manage/commands/<id>/cancel', (Request req, String id) async {
    final a = await device(req);
    final u = await admin.requireSession(a, req.headers['x-session-token']);
    return _json(200, await commands.cancel(a, u, id));
  });
  r.get('/desktop/relay/next', (Request req) async {
    final d = await desktop(req);
    final q = req.url.queryParameters;
    final waitMs = int.tryParse(q['waitMs'] ?? '0') ?? 0;
    final max = int.tryParse(q['max'] ?? '20') ?? 20;
    return _json(200, {
      'items': await commands.next(d, waitMs: waitMs, max: max),
    });
  });
  r.post('/desktop/relay/results', (Request req) async {
    final d = await desktop(req);
    final b = await _body(req);
    return _json(200, {'results': await commands.results(d, b['results'])});
  });
}

String _ip(Request req) {
  final info = req.context['shelf.io.connection_info'];
  return info is HttpConnectionInfo ? info.remoteAddress.address : 'unknown';
}

Future<Map<String, Object?>> _body(Request req) => readJsonObject(req);

Response _json(int status, Object body) => Response(
  status,
  body: jsonEncode(body),
  headers: {'content-type': 'application/json; charset=utf-8'},
);
