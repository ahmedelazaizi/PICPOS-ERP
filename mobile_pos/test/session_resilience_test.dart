import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/session/connection_tracker.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';

const _fp = 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12';

class _Desktop {
  /// What every authenticated call answers (null = 200).
  Object? failWith;
  final seenAuth = <String?>[];
  final fingerprints = <String>[];

  ApiResponse handle(ApiRequest r) {
    switch (r.path) {
      case '/api/m1/info':
        return const ApiResponse(200, '{"serverId":"s","apiLevel":1,"tls":true}');
      case '/api/pair':
        return const ApiResponse(
          200,
          '{"token":"DEVTOKEN","deviceId":"x","branchId":3,"branchCode":"B3","terminalCode":"B3-T01"}',
        );
      case '/api/auth/session':
        return const ApiResponse(200, '{"token":"SESS","userId":9,"expiresInMs":1000}');
    }
    seenAuth.add(r.headers['authorization']);
    final failure = failWith;
    if (failure != null) throw failure;
    return const ApiResponse(200, '{}');
  }

  PosClientFactory get factory => (uri, fp, creds) {
    fingerprints.add(fp);
    return DeviceLanClient(
      transport: FakeTransport(TransportKind.lan, baseUri: uri, handler: handle),
      headers: const ApiHeaderBuilder(appVersion: 't'),
      kind: PosSession.kind,
      credentials: creds,
    );
  };
}

Future<PosHoldsStore> _memoryStore(SecretStore _) async => PosHoldsStore.memory();

PairingPayload _payload(DateTime exp) => PairingPayload(
  version: 2,
  kind: PairingKind.pos,
  url: Uri.parse('https://192.168.1.10:8443'),
  code: 'ABCD2345',
  fingerprint: _fp,
  expiresAt: exp,
  branchId: 3,
);

ApiError _http(int status, String body, [Map<String, String> h = const {}]) =>
    ApiError.fromResponse(status, body, h);

void main() {
  final t0 = DateTime(2026, 11, 8, 14);
  late _Desktop desktop;
  late MemorySecretStore secrets;
  late DateTime clock;

  PosSession newSession() => PosSession(
    secrets,
    clientFactory: desktop.factory,
    holdsStoreFactory: _memoryStore,
    now: () => clock,
  );

  setUp(() {
    desktop = _Desktop();
    secrets = MemorySecretStore();
    clock = t0;
  });

  Future<PosSession> pairedAndSignedIn() async {
    final session = newSession();
    await session.pair(_payload(t0.add(const Duration(minutes: 10))));
    await session.login('cashier', 'pw');
    return session;
  }

  group('the pairing persists', () {
    test('token, device id, URL, fingerprint and branch survive an app kill', () async {
      await pairedAndSignedIn();
      for (final key in [
        'pos.url',
        'pos.fingerprint',
        'pos.deviceId',
        'pos.deviceToken',
        'pos.branchId',
        'pos.sessionToken',
      ]) {
        expect(await secrets.read(key), isNotNull, reason: key);
      }

      final restarted = newSession();
      await restarted.restore();

      expect(restarted.paired, isTrue);
      expect(restarted.loggedIn, isTrue);
      expect(restarted.client!.credentials.deviceToken, 'DEVTOKEN');
      expect(restarted.client!.credentials.deviceId, isNotEmpty);
      expect(restarted.serverUrl.toString(), 'https://192.168.1.10:8443');
      expect(restarted.branchId, 3);
      expect(desktop.fingerprints.last, _fp, reason: 'the pin is restored with it');
    });

    test('the payload `exp` is only checked while pairing, never after', () async {
      final session = newSession();
      await session.pair(_payload(t0.add(const Duration(minutes: 10))));
      await session.login('cashier', 'pw');

      for (final later in [
        const Duration(minutes: 11),
        const Duration(minutes: 30),
        const Duration(hours: 12, minutes: 1),
      ]) {
        clock = t0.add(later);
        final restarted = newSession();
        await restarted.restore();
        await restarted.verifyStillPaired();
        expect(restarted.paired, isTrue, reason: '$later after the code expired');
        expect(restarted.client!.credentials.deviceToken, 'DEVTOKEN');
      }
      // The same expired payload only stops a NEW pairing.
      await expectLater(
        newSession().pair(_payload(t0.add(const Duration(minutes: 10)))),
        throwsA(isA<PosPairingError>().having((e) => e.code, 'code', 'expired')),
      );
    });

    test('the same device token is accepted again after 30 minutes and after 12 h', () async {
      final session = await pairedAndSignedIn();
      desktop.seenAuth.clear();
      for (final later in [const Duration(minutes: 30), const Duration(hours: 12)]) {
        clock = t0.add(later);
        await session.client!.probe('/api/branches');
      }
      expect(desktop.seenAuth, ['Bearer DEVTOKEN', 'Bearer DEVTOKEN']);
      expect(session.paired, isTrue);
    });
  });

  group('only 401 device_revoked unpairs', () {
    final transient = <String, Object>{
      '403 server not accepting API requests (restarting)': _http(
        403,
        '{"error":"Server not accepting API requests"}',
      ),
      '403 invalid API token': _http(403, '{"error":"Invalid API token"}'),
      '429 rate limit': _http(429, '{"error":"rate_limited"}', {'retry-after': '3'}),
      '503': _http(503, '{"error":"unavailable"}'),
      '500': _http(500, 'oops'),
      'timeout': ApiError.network(TimeoutException('no answer')),
      'socket error': ApiError.network(const SocketException('Connection refused')),
    };
    transient.forEach((name, error) {
      test('$name keeps the stored pairing (verify at start and a live call)', () async {
        final session = await pairedAndSignedIn();
        desktop.failWith = error;

        await session.verifyStillPaired();
        await session.handleCallFailure(error);

        expect(session.paired, isTrue);
        expect(session.loggedIn, isTrue, reason: 'not even signed out');
        expect(session.unpairNotice, isNull);
        expect(await secrets.read('pos.deviceToken'), 'DEVTOKEN');
        expect(await secrets.read('pos.fingerprint'), _fp);
        expect(await secrets.read('pos.url'), isNotNull);
      });
    });

    test('M1PosApiError wrappers behave the same', () async {
      final session = await pairedAndSignedIn();
      await session.handleCallFailure(M1PosApiError(_http(403, '{"error":"Invalid API token"}')));
      expect(session.paired, isTrue);
    });

    test('device_revoked wipes the pairing and leaves the notice', () async {
      final session = await pairedAndSignedIn();
      desktop.failWith = _http(401, '{"error":"device_revoked"}');

      await session.verifyStillPaired();

      expect(session.paired, isFalse);
      expect(session.unpairNotice, isNotNull);
      expect(await secrets.read('pos.deviceToken'), isNull);
    });

    test('device_revoked on a live call also unpairs', () async {
      final session = await pairedAndSignedIn();
      await session.handleCallFailure(
        M1PosApiError(_http(401, '{"error":"device_revoked"}')),
      );
      expect(session.paired, isFalse);
    });
  });

  group('the cashier session (about 12 h) is not the pairing', () {
    test('a 401 session expiry asks for the sign-in again and keeps the pairing', () async {
      final session = await pairedAndSignedIn();
      await session.handleCallFailure(
        M1PosApiError(_http(401, '{"error":"session_expired"}')),
      );

      expect(session.loggedIn, isFalse);
      expect(session.sessionExpired, isTrue);
      expect(session.paired, isTrue);
      expect(await secrets.read('pos.deviceToken'), 'DEVTOKEN');
      expect(await secrets.read('pos.sessionToken'), isNull);

      await session.login('cashier', 'pw');
      expect(session.loggedIn, isTrue);
      expect(session.sessionExpired, isFalse);
    });

    test('a business 403 changes nothing', () async {
      final session = await pairedAndSignedIn();
      await session.handleCallFailure(
        M1PosApiError(_http(403, '{"error":"price_discount_policy_violation"}')),
      );
      expect(session.loggedIn, isTrue);
    });
  });

  group('ConnectionTracker', () {
    test('one failure after a success is a blip; two in a row are offline', () {
      final tracker = ConnectionTracker();
      expect(tracker.online, isFalse, reason: 'nothing heard yet');
      tracker.success();
      expect(tracker.online, isTrue);
      tracker.failure(ApiError.network(TimeoutException('x')));
      expect(tracker.offline, isFalse);
      tracker.failure(ApiError.network(TimeoutException('x')));
      expect(tracker.offline, isTrue);
      tracker.success();
      expect(tracker.offline, isFalse);
      expect(tracker.consecutiveFailures, 0);
    });

    test('before any success a single failure already shows the problem', () {
      final tracker = ConnectionTracker()..failure(Exception('x'));
      expect(tracker.offline, isTrue);
    });

    test('a requested check is definitive', () {
      final tracker = ConnectionTracker()..success();
      tracker.failure(Exception('x'));
      tracker.confirmOffline();
      expect(tracker.offline, isTrue);
    });

    test('failure reasons are plain keys', () {
      String key(Object e) => connectionFailureKey(e);
      expect(key(ApiError.network(TimeoutException('x'))), 'timeout');
      expect(key(ApiError.network(Exception('Connection refused'))), 'refused');
      expect(key(ApiError.network(Exception('Failed host lookup'))), 'unreachable');
      expect(key(ApiError.network(Exception('HandshakeException'))), 'certificate');
      expect(key(ApiError.network(Exception('boom'))), 'network');
      expect(
        key(M1PosApiError(_http(403, '{"error":"Server not accepting API requests"}'))),
        'restarting',
      );
      expect(key(_http(429, '{"error":"rate_limited"}')), 'rateLimited');
      expect(key(_http(500, 'x')), 'serverError');
      expect(key(const FormatException('x')), 'badReply');
      expect(key(StateError('x')), 'unknown');
    });
  });
}
