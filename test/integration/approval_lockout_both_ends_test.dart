// Defects 365/366 — BOTH ENDS over a real loopback socket: the REAL
// ApiApprovalHandler (production router + middleware, LanHost harness) and the
// REAL phone client (M1PosApiClient.grantApproval over HttpApiTransport).
//
//  * a refusal reaches the phone as its machine code (not the English text);
//  * the 429 lockout carries `retryAfterSeconds` (whole seconds left) next to
//    the unchanged `error`/`code`, and the phone reads it;
//  * the lock itself is unchanged (5 failures, 15 minutes);
//  * the lock is audited ONCE (`manager_approval_denied`, reason locked_out);
//  * an old reply without the field still reads (client side).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/api/server_login_throttle.dart';

import '../helpers/lan_host_harness.dart';

const _op = 'pos_expense';
const _approverPw = 'Appr#Strong123';

void main() {
  late LanHost host;
  late HostFixture fx;
  late LanDevice req;
  late M1PosApiClient phone;
  late HttpApiTransport http;
  final devices = <LanDevice>[];

  setUp(() async {
    ApprovalProofStore.resetForTesting();
    host = await LanHost.start();
    fx = await HostFixture.seed(host.db);
    final base = await host.serve();
    final raw = host.overHttp(base);

    final perms = await host.db.getAllPermissions();
    final roleId = await host.db.into(host.db.roles).insert(
        RolesCompanion.insert(name: 'معتمد (both ends)'));
    await host.db.setRolePermissions(
        roleId, [for (final p in perms) if (p.code == _op) p.id]);
    final approverId = await host.db.createUser(
        username: 'appr', password: _approverPw, displayName: 'Approver', roleId: roleId);
    await host.db.setUserBranchAccess(approverId, [fx.branch1, fx.branch2]);

    req = LanDevice(raw, 'c-b2', rolesFrom: host.db);
    devices.add(req);
    expect((await req.pair((await host.issue(kind: 'client', branchId: fx.branch2)).code)).status, 200);
    expect((await req.login('b2cashier', HostFixture.b2Pw)).status, 200);

    http = HttpApiTransport(
      kind: TransportKind.lan,
      baseUri: Uri.parse(base),
      policy: UrlPolicy.development,
    );
    phone = M1PosApiClient(
      transport: http,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: ApiCredentials(
        deviceId: 'c-b2',
        deviceToken: req.deviceToken,
        sessionToken: req.session,
      ),
    );
  });

  tearDown(() async {
    http.close();
    for (final d in devices) {
      await d.dispose();
    }
    devices.clear();
    await host.close();
  });

  Future<M1PosApiError> refused({String user = 'appr', String pw = 'wrong-pw'}) async {
    try {
      await phone.grantApproval(permission: _op, username: user, password: pw);
    } on M1PosApiError catch (e) {
      return e;
    }
    fail('the office should have refused');
  }

  Future<List<String>> deniedAudit() async => [
        for (final l in await host.db.select(host.db.activityLogs).get())
          if (l.action == 'manager_approval_denied') l.description
      ];

  test('the phone receives the machine code of each refusal, not the text', () async {
    final bad = await refused();
    expect([bad.error.status, bad.code], [401, 'invalid_credentials']);
    expect(bad.error.message, 'Invalid credentials');

    final self = await refused(user: 'b2cashier', pw: HostFixture.b2Pw);
    expect([self.error.status, self.code], [403, 'self_approval']);

    final noRights = await refused(user: 'acct1', pw: HostFixture.acctPw);
    expect([noRights.error.status, noRights.code], [403, 'approver_not_authorised']);
  });

  test('a good approval still returns the proof', () async {
    final proof = await phone.grantApproval(
        permission: _op, username: 'appr', password: _approverPw);
    expect(proof, isNotEmpty);
  });

  test('429 carries retryAfterSeconds; the phone reads it; the old fields stay', () async {
    ServerLoginThrottle.reset();
    for (var i = 0; i < ServerLoginThrottle.maxAttempts; i++) {
      expect((await refused(pw: 'wrong-$i')).code, 'invalid_credentials');
    }
    // The wire body, byte for byte what an old phone also receives.
    final wire = await req.post('/api/approvals/grant',
        {'permission': _op, 'username': 'appr', 'password': _approverPw});
    expect(wire.status, 429);
    final body = wire.json;
    expect(body['code'], 'locked_out');
    expect(body['error'], 'Too many attempts, try again later');
    expect(body['retryAfterSeconds'], isA<int>());
    final seconds = body['retryAfterSeconds'] as int;
    expect(seconds, inInclusiveRange(
        ServerLoginThrottle.lockoutDuration.inSeconds - 60,
        ServerLoginThrottle.lockoutDuration.inSeconds));
    expect(body.keys.toSet(), {'error', 'code', 'retryAfterSeconds'});

    final e = await refused(pw: _approverPw); // even the RIGHT password is locked out
    expect([e.error.status, e.code], [429, 'locked_out']);
    expect(e.kind, ApiErrorKind.rateLimited);
    expect(e.retryAfterSeconds, inInclusiveRange(
        ServerLoginThrottle.lockoutDuration.inSeconds - 60,
        ServerLoginThrottle.lockoutDuration.inSeconds));
  });

  test('the lock limits are unchanged (5 / 15 minutes)', () {
    expect(ServerLoginThrottle.maxAttempts, 5);
    expect(ServerLoginThrottle.lockoutDuration, const Duration(minutes: 15));
  });

  test('locked_out is audited once per lock, not once per request', () async {
    ServerLoginThrottle.reset();
    for (var i = 0; i < ServerLoginThrottle.maxAttempts; i++) {
      await refused(pw: 'wrong-$i');
    }
    for (var i = 0; i < 4; i++) {
      expect((await refused()).code, 'locked_out');
    }
    final denied = await deniedAudit();
    expect(denied.where((d) => d.contains('reason=locked_out')), hasLength(1));
    expect(denied.where((d) => d.contains('reason=invalid_credentials')),
        hasLength(ServerLoginThrottle.maxAttempts));
    // No secret reaches the audit line.
    expect(denied.join('\n'), isNot(contains('wrong-')));
    expect(denied.join('\n'), isNot(contains(_approverPw)));
  });

  test('a NEW lock after the old one expired is audited again', () async {
    ServerLoginThrottle.reset();
    for (var i = 0; i < ServerLoginThrottle.maxAttempts; i++) {
      await refused(pw: 'wrong-$i');
    }
    expect((await refused()).code, 'locked_out');
    ServerLoginThrottle.recordSuccess('approval:requester:${fx.cashierB2Id}');
    ServerLoginThrottle.recordSuccess('approval:user:appr');
    for (var i = 0; i < ServerLoginThrottle.maxAttempts; i++) {
      await refused(pw: 'again-$i');
    }
    expect((await refused()).code, 'locked_out');
    expect((await deniedAudit()).where((d) => d.contains('reason=locked_out')), hasLength(2));
  });

  test('ServerLoginThrottle helpers: seconds left, read-only, 0 when not locked', () {
    ServerLoginThrottle.reset();
    expect(ServerLoginThrottle.lockoutRemainingSeconds('k'), 0);
    for (var i = 0; i < ServerLoginThrottle.maxAttempts - 1; i++) {
      ServerLoginThrottle.recordFailure('k');
    }
    expect(ServerLoginThrottle.lockoutRemainingSeconds('k'), 0);
    expect(ServerLoginThrottle.markLockoutAudited('k'), isFalse);
    ServerLoginThrottle.recordFailure('k');
    final left = ServerLoginThrottle.lockoutRemainingSeconds('k');
    expect(left, inInclusiveRange(899, 900));
    expect(ServerLoginThrottle.isLockedOut('k'), isTrue);
    expect(ServerLoginThrottle.markLockoutAudited('k'), isTrue);
    expect(ServerLoginThrottle.markLockoutAudited('k'), isFalse);
    ServerLoginThrottle.reset();
  });

  test('an OLD office reply (429 without the field) is still read by the phone', () {
    final err = ApiError.fromResponse(429,
        jsonEncode({'error': 'Too many attempts, try again later', 'code': 'locked_out'}));
    expect(err.bodyCode, 'locked_out');
    expect(err.retryAfter, isNull);
    expect(err.kind, ApiErrorKind.rateLimited);
    // The legacy .code (the error text) is unchanged for every other caller.
    expect(err.code, 'Too many attempts, try again later');
    final withField = ApiError.fromResponse(429,
        '{"error":"x","code":"locked_out","retryAfterSeconds":840}');
    expect(withField.retryAfter, const Duration(seconds: 840));
    // The Retry-After header still wins when both exist.
    final both = ApiError.fromResponse(
        429, '{"error":"x","code":"locked_out","retryAfterSeconds":840}', {'retry-after': '30'});
    expect(both.retryAfter, const Duration(seconds: 30));
  });
}