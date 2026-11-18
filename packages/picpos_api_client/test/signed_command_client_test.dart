import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

/// S4 client side (.agents/qa/admin_security_plan.md §5.2/§7.1):
/// `submitSignedCommand` (v2 body `{envelope, sig}`), `cancelCommand`,
/// explicit `serverTime`, and the property the whole design rests on: a
/// malicious cloud relaying the command cannot alter it undetected.
void main() {
  final deviceSeed = List<int>.generate(32, (i) => i + 1);
  final desktopSeed = List<int>.generate(32, (i) => 100 + i);
  final t0 = DateTime.utc(2026, 11, 20, 10);

  late PayloadSigner device;
  late String devicePub;
  late String aud;
  late FakeTransport t;
  late CloudManageClient c;

  Future<SignedCommand> signed({
    String id = '00112233445566778899aabbccddeeff',
    String type = 'journal.approve',
    Map<String, Object?> params = const {'entryId': 'e-9', 'branchId': 3},
  }) async => signCommandEnvelope(
    CommandEnvelope.build(
      aud: aud,
      deviceId: 'dev-1',
      userId: 'user-1',
      id: id,
      type: type,
      params: params,
      expectedVersion: 'v7',
      iat: t0.millisecondsSinceEpoch,
      pinAt: t0.millisecondsSinceEpoch - 1000,
    ),
    device,
  );

  Future<CommandVerdict> verifyAtDesktop(Object? envelope, String? sig) =>
      verifyCommandEnvelope(
        envelope,
        sig,
        devicePublicKeyBase64: devicePub,
        expectedAudience: aud,
        expectedDeviceId: 'dev-1',
        expectedUserId: 'user-1',
        now: t0,
      );

  setUp(() async {
    device = await PayloadSigner.fromSeed(deviceSeed);
    devicePub = await device.publicKeyBase64();
    final desktop = await PayloadSigner.fromSeed(desktopSeed);
    aud = await commandAudience(await desktop.publicKeyBase64());
    t = FakeTransport(
      TransportKind.cloud,
      handler: (_) => const ApiResponse(202, '{"status":"queued"}'),
    );
    c = CloudManageClient(
      transport: t,
      headers: const ApiHeaderBuilder(appVersion: '0.2.0'),
      credentials: const ApiCredentials(
        deviceId: 'dev-1',
        deviceToken: 'tok',
        sessionToken: 'sess',
      ),
    );
  });

  group('submitSignedCommand', () {
    test('posts {envelope, sig} verbatim with the id as idempotency key', () async {
      final cmd = await signed();
      t.handler = (_) => ApiResponse(
        202,
        jsonEncode({
          'status': 'queued',
          'expiresAt': '2026-11-27T10:00:00.000Z',
          'serverTime': t0.millisecondsSinceEpoch,
        }),
      );
      final r = await c.submitSignedCommand(cmd);
      final req = t.requests.single;
      expect(req.method, 'POST');
      expect(req.path, ManageRoutes.commands);
      expect(req.headers[ApiHeaderNames.idempotencyKey], cmd.envelope['id']);
      expect(req.body, {'envelope': cmd.envelope, 'sig': cmd.signature});
      expect((req.body as Map).containsKey('commandId'), isFalse);
      expect(r.status, RemoteStatus.queued);
      expect(r.serverTime, t0);
      expect(r.expiresAt, DateTime.utc(2026, 11, 27, 10));
    });

    test('a retry sends the very same bytes', () async {
      final cmd = await signed();
      await c.submitSignedCommand(cmd);
      await c.submitSignedCommand(cmd);
      expect(
        jsonEncode(t.requests[0].body),
        jsonEncode(t.requests[1].body),
      );
    });

    test('malformed envelope and financial types stay out of the wire', () async {
      final cmd = await signed();
      await expectLater(
        c.submitSignedCommand(
          SignedCommand(
            envelope: {...cmd.envelope, 'extra': 1},
            signature: cmd.signature,
          ),
        ),
        throwsArgumentError,
      );
      await expectLater(
        c.submitSignedCommand(await signed(type: 'journal.create')),
        throwsArgumentError,
      );
      expect(t.requests, isEmpty);
    });

    test('cloud rejections surface as typed errors', () async {
      t.handler = (_) =>
          const ApiResponse(400, '{"error":"unsigned_command"}');
      await expectLater(
        c.submitSignedCommand(await signed()),
        throwsA(
          isA<ApiError>().having((e) => e.code, 'code', 'unsigned_command'),
        ),
      );
    });
  });

  group('cancelCommand', () {
    test('POSTs the cancel route and parses the cancelled state', () async {
      t.handler = (_) => ApiResponse(
        200,
        jsonEncode({
          'id': 'abc',
          'status': 'expired',
          'reason': 'cancelled',
          'serverTime': 5000,
        }),
      );
      final r = await c.cancelCommand('abc');
      final req = t.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/manage/commands/abc/cancel');
      expect(req.path, ManageRoutes.commandCancel('abc'));
      expect(req.headers[ApiHeaderNames.sessionToken], 'sess');
      expect(r.status, RemoteStatus.expired);
      expect(r.reason, 'cancelled');
      expect(r.serverTime, DateTime.fromMillisecondsSinceEpoch(5000, isUtc: true));
    });

    test('a command already taken by the desktop is a typed conflict', () async {
      t.handler = (_) =>
          const ApiResponse(409, '{"error":"command_not_cancellable"}');
      await expectLater(
        c.cancelCommand('abc'),
        throwsA(
          isA<ApiError>()
              .having((e) => e.kind, 'kind', ApiErrorKind.conflict)
              .having((e) => e.code, 'code', 'command_not_cancellable'),
        ),
      );
    });

    test('the id is URL-encoded', () async {
      await c.cancelCommand('a/b c');
      expect(t.requests.single.path, '/manage/commands/a%2Fb%20c/cancel');
    });
  });

  group('serverTime', () {
    test('login exposes the explicit cloud clock', () async {
      t.handler = (_) => ApiResponse(
        200,
        jsonEncode({
          'sessionToken': 'sess',
          'expiresAt': '2026-11-20T22:00:00.000Z',
          'serverTime': t0.millisecondsSinceEpoch,
          'user': {'globalId': 'user-1', 'username': 'owner'},
        }),
      );
      final s = await c.login(username: 'owner', password: 'pw');
      expect(s.serverTime, t0);
    });

    test('an older cloud without serverTime yields null', () async {
      t.handler = (_) => const ApiResponse(
        200,
        '{"sessionToken":"s","expiresAt":"2026-11-20T22:00:00.000Z","user":{"globalId":"u","username":"o"}}',
      );
      expect((await c.login(username: 'o', password: 'p')).serverTime, isNull);
    });
  });

  group('malicious cloud', () {
    /// What the (possibly compromised) cloud holds after the phone posted.
    Future<Map<String, Object?>> relayed() async {
      await c.submitSignedCommand(await signed());
      return (jsonDecode(jsonEncode(t.requests.single.body)) as Map)
          .cast<String, Object?>();
    }

    test('the untouched relay is accepted by the desktop', () async {
      final r = await relayed();
      final v = await verifyAtDesktop(r['envelope'], r['sig'] as String);
      expect(v.accepted, isTrue, reason: '${v.rejection}');
      expect(v.envelope!.params, {'entryId': 'e-9', 'branchId': 3});
    });

    test('changing any single envelope field breaks the signature', () async {
      final r = await relayed();
      final env = (r['envelope'] as Map).cast<String, Object?>();
      final tampered = <String, Object?>{
        'type': 'journal.reject',
        'params': {'entryId': 'e-666', 'branchId': 3},
        'ev': 'v8',
        'exp': (env['exp'] as int) + 1,
        'iat': (env['iat'] as int) + 1,
        'pinAt': (env['pinAt'] as int) + 1,
        'did': 'dev-2',
        'uid': 'user-2',
        'id': 'ffeeddccbbaa99887766554433221100',
      };
      for (final e in tampered.entries) {
        final altered = {...env, e.key: e.value};
        final v = await verifyAtDesktop(altered, r['sig'] as String);
        expect(v.accepted, isFalse, reason: e.key);
        expect(
          v.rejection,
          CommandRejectCodes.signatureInvalid,
          reason: e.key,
        );
      }
    });

    test('the cloud cannot extend exp, swap sig, strip sig or add a field', () async {
      final r = await relayed();
      final env = (r['envelope'] as Map).cast<String, Object?>();
      final other = await signed(id: 'ffeeddccbbaa99887766554433221100');

      expect(
        (await verifyAtDesktop(
          {...env, 'exp': (env['exp'] as int) + 86400000},
          r['sig'] as String,
        )).rejection,
        CommandRejectCodes.signatureInvalid,
      );
      expect(
        (await verifyAtDesktop(env, other.signature)).rejection,
        CommandRejectCodes.signatureInvalid,
      );
      expect(
        (await verifyAtDesktop(env, null)).rejection,
        CommandRejectCodes.unsignedCommand,
      );
      expect(
        (await verifyAtDesktop({...env, 'extra': 1}, r['sig'] as String))
            .rejection,
        CommandRejectCodes.malformedCommand,
      );
    });

    test('a command forged by the cloud itself (its own key) is rejected', () async {
      final cloudKey = await PayloadSigner.fromSeed(
        List<int>.generate(32, (i) => 250 - i),
      );
      final forged = await signCommandEnvelope(
        CommandEnvelope.build(
          aud: aud,
          deviceId: 'dev-1',
          userId: 'user-1',
          id: '0123456789abcdef0123456789abcdef',
          type: 'journal.approve',
          params: {'entryId': 'e-1'},
          expectedVersion: 'v1',
          iat: t0.millisecondsSinceEpoch,
          pinAt: t0.millisecondsSinceEpoch,
        ),
        cloudKey,
      );
      final v = await verifyAtDesktop(forged.envelope, forged.signature);
      expect(v.rejection, CommandRejectCodes.signatureInvalid);
    });

    test('an unmodified relay after exp is expired and a replayed id is refused', () async {
      final r = await relayed();
      final late = t0.add(const Duration(days: 8));
      final expired = await verifyCommandEnvelope(
        r['envelope'],
        r['sig'] as String,
        devicePublicKeyBase64: devicePub,
        expectedAudience: aud,
        expectedDeviceId: 'dev-1',
        expectedUserId: 'user-1',
        now: late,
      );
      expect(expired.rejection, CommandRejectCodes.commandExpired);
      final replay = await verifyCommandEnvelope(
        r['envelope'],
        r['sig'] as String,
        devicePublicKeyBase64: devicePub,
        expectedAudience: aud,
        expectedDeviceId: 'dev-1',
        expectedUserId: 'user-1',
        now: t0,
        isNonceUsed: (_) => true,
      );
      expect(replay.rejection, CommandRejectCodes.commandReplayed);
    });
  });
}
