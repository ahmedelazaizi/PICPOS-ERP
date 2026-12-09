// Permanent PostgreSQL test for the conditional-grant semantics (replaces three
// empty skipped bodies in cond_grant_semantics_test.dart / cond_grant_mitigations_test.dart):
// syncUsers keeps the devices of a conditional holder and revokes them when the
// code and the cond: marker are both gone; AdminCommands.create gives
// 403 approval_required for a conditional grant (nothing queued), permission_denied
// with no grant, and accepts a full grant.
// Uses the shared Harness (own schema per test, dropped afterwards; TEST_DB_* env).
// Skips itself with a clear reason when no PostgreSQL is reachable.
@Tags(['postgres'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';
import 'package:uuid/uuid.dart';

import 'support/harness.dart';
import 'support/signed_command.dart';

/// Returns a skip reason when the test database is unreachable, else null.
Future<String?> _pgUnavailable() async {
  final env = Platform.environment;
  final host = env['TEST_DB_HOST'] ?? 'localhost';
  final port = int.parse(env['TEST_DB_PORT'] ?? '55432');
  try {
    final s = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
    s.destroy();
    return null;
  } catch (_) {
    return 'PostgreSQL is not reachable at $host:$port (set TEST_DB_HOST/TEST_DB_PORT or run docker compose up -d postgres)';
  }
}

Future<void> main() async {
  final skipReason = await _pgUnavailable();
  group('conditional grant on PostgreSQL', () {
    _suite();
  }, skip: skipReason);
}

void _suite() {
  late Harness h;
  late Map<String, String> desk;
  const password = 'mobile-pass-1';

  Map<String, Object?> user(String gid, List<String> perms, int version) => {
        'globalId': gid,
        'username': gid,
        'mobileEnabled': true,
        'mobilePasswordHash': hashPin(password, iterations: 1000),
        'permissions': perms,
        'branchScope': <int>[],
        'version': version,
      };

  Future<(int, Map<String, dynamic>)> push(String gid, List<String> perms, int v) =>
      h.call('POST', '/desktop/users', headers: desk, body: {'users': [user(gid, perms, v)]});

  Future<Map<String, String>> pairLogin(String gid) async {
    var (st, b) = await h.call('POST', '/desktop/admin-pairing-codes', headers: desk, body: {'userGlobalId': gid});
    expect(st, 201, reason: '$b');
    final did = const Uuid().v4();
    (st, b) = await h.call('POST', '/manage/pair', body: {'code': b['code'], 'deviceId': did});
    expect(st, 200, reason: '$b');
    final dh = {'authorization': 'Bearer ${b['deviceToken']}', 'x-device-id': did};
    (st, b) = await h.call('POST', '/manage/login', headers: dh, body: {'username': gid, 'password': password});
    expect(st, 200, reason: '$b');
    return {...dh, 'x-session-token': b['sessionToken'] as String};
  }

  setUp(() async {
    h = await Harness.start();
    final (st, b) = await h.call('POST', '/admin/desktop-links',
        headers: {'x-admin-key': Harness.adminKey}, body: {'companyGlobalId': Demo.companyGid});
    expect(st, 201, reason: '$b');
    desk = {'authorization': 'Bearer ${b['linkSecret']}', 'x-desktop-link': b['linkId'] as String};
    await h.call('POST', '/desktop/link/signing-key',
        headers: desk, body: {'publicKey': base64Encode(List<int>.filled(32, 0))});
  });
  tearDown(() async => h.stop());

  test('syncUsers: cond:mobile_admin_access alone keeps devices; no code and no cond revokes them', () async {
    var (st, b) = await push('u1', ['mobile_admin_access'], 1);
    expect(st, 200, reason: '$b');
    await pairLogin('u1');
    (st, b) = await push('u1', ['cond:mobile_admin_access'], 2);
    expect(st, 200, reason: '$b');
    expect(b['devicesRevoked'], 0, reason: 'conditional access must not revoke devices');
    (st, b) = await h.call('GET', '/desktop/admin-devices', headers: desk);
    expect((b['devices'] as List).single, containsPair('revoked', false));
    (st, b) = await push('u1', ['approve_journal'], 3);
    expect(b['devicesRevoked'], 1, reason: 'no access code and no cond: marker => revoke');
    (st, b) = await h.call('GET', '/desktop/admin-devices', headers: desk);
    expect((b['devices'] as List).single, containsPair('revoked', true));
  });

  test('AdminCommands.create: conditional grant => 403 approval_required, nothing queued', () async {
    final (st0, b0) = await push('u2', ['mobile_admin_access', 'approve_journal', 'cond:approve_journal'], 1);
    expect(st0, 200, reason: '$b0');
    final s = await pairLogin('u2');
    final (st, b) = await h.call('POST', '/manage/commands',
        headers: s,
        body: signedCommandBody(did: s['x-device-id']!, uid: 'u2', type: 'journal.approve', params: {'entryId': 4}));
    expect(st, 403, reason: '$b');
    expect(b['error'], 'approval_required');
    final q = await h.db.query('SELECT count(*) FROM relay_queue');
    expect(q.first[0], 0);
  });

  test('AdminCommands.create: no grant => permission_denied; full grant => accepted', () async {
    await push('u3', ['mobile_admin_access'], 1);
    await push('u4', ['mobile_admin_access', 'approve_journal'], 1);
    final s3 = await pairLogin('u3');
    var (st, b) = await h.call('POST', '/manage/commands',
        headers: s3,
        body: signedCommandBody(did: s3['x-device-id']!, uid: 'u3', type: 'journal.approve', params: {'entryId': 4}));
    expect(st, 403, reason: '$b');
    expect(b['error'], 'permission_denied');
    final s4 = await pairLogin('u4');
    (st, b) = await h.call('POST', '/manage/commands',
        headers: s4,
        body: signedCommandBody(did: s4['x-device-id']!, uid: 'u4', type: 'journal.approve', params: {'entryId': 4}));
    expect(st, anyOf(200, 201, 202), reason: '$b');
    final q = await h.db.query('SELECT count(*) FROM relay_queue');
    expect(q.first[0], 1);
  });
}