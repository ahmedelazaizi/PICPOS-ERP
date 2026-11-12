import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/connection_reason_line.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/websocket_sync_client.dart';
import 'package:picpos_erp/services/ws_connection_recovery.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FixedRandom implements Random {
  _FixedRandom(this.v);
  final double v;
  @override
  double nextDouble() => v;
  @override
  bool nextBool() => false;
  @override
  int nextInt(int max) => 0;
}

class _FakeProbe implements SchemeProbe {
  _FakeProbe(this.result);
  SchemeProbeResult result;
  int calls = 0;
  @override
  Future<SchemeProbeResult> probe(String host, int port) async {
    calls++;
    return result;
  }
}

const _handshake = 'WebSocketChannelException: HandshakeException: '
    'Connection terminated during handshake';
const _pin = 'aa:bb:cc';

ConnectionRecovery _recovery(
  _FakeProbe probe, {
  String? pin,
  Future<bool> Function()? rediscover,
  List<String>? logs,
}) =>
    ConnectionRecovery(
      probe: probe,
      pinnedFingerprint: (_, _) => pin,
      rediscover: rediscover ?? () async => false,
      backoff: ReconnectBackoff(random: _FixedRandom(1.0)),
      log: (l) => logs?.add(l),
    );

void main() {
  group('ReconnectBackoff', () {
    test('schedule is 1,2,4,8,15,30 then capped at 30 s', () {
      final b = ReconnectBackoff(random: _FixedRandom(1.0));
      final secs = List.generate(9, (_) => b.next().inSeconds);
      expect(secs, [1, 2, 4, 8, 15, 30, 30, 30, 30]);
    });

    test('jitter only shortens (x0.8..1.0) and never exceeds the cap', () {
      final lo = ReconnectBackoff(random: _FixedRandom(0.0));
      final first = lo.next();
      expect(first.inMilliseconds, 800);
      for (var i = 0; i < 20; i++) {
        final d = ReconnectBackoff(random: Random(i));
        for (var k = 0; k < 8; k++) {
          final ms = d.next().inMilliseconds;
          expect(ms, lessThanOrEqualTo(30000));
          expect(ms, greaterThanOrEqualTo(800));
        }
      }
    });

    test('reset restarts from 1 s', () {
      final b = ReconnectBackoff(random: _FixedRandom(1.0));
      b.next();
      b.next();
      b.next();
      b.reset();
      expect(b.next().inSeconds, 1);
      expect(b.attempts, 1);
    });
  });

  group('allowSchemeProbe (no silent downgrade)', () {
    test('pinned TLS host is never probed over plain HTTP', () {
      expect(
          allowSchemeProbe(probeTls: false, storedTls: true, hostPinned: true),
          isFalse);
    });
    test('unpinned host may switch either way; pinned host may stay TLS', () {
      expect(
          allowSchemeProbe(probeTls: false, storedTls: true, hostPinned: false),
          isTrue);
      expect(
          allowSchemeProbe(probeTls: true, storedTls: true, hostPinned: true),
          isTrue);
      expect(
          allowSchemeProbe(probeTls: true, storedTls: false, hostPinned: false),
          isTrue);
    });
  });

  group('ConnectionRecovery decisions', () {
    test(
        'server restarted on plain HTTP while device is TLS-pinned: '
        'shows Arabic TLS message, never rediscovers, keeps backing off',
        () async {
      final probe = _FakeProbe(const SchemeProbeResult(ProbedScheme.http));
      var rediscovered = 0;
      final logs = <String>[];
      final r = _recovery(probe, pin: _pin, logs: logs, rediscover: () async {
        rediscovered++;
        return true;
      });
      final delays = <int>[];
      for (var i = 0; i < 4; i++) {
        final d = await r.onFailure(_handshake,
            host: '10.0.0.5', port: 8080, currentTls: true);
        expect(d.retryNow, isFalse);
        delays.add(d.delay.inSeconds);
      }
      expect(delays, [1, 2, 4, 8]);
      expect(rediscovered, 0, reason: 'must not follow a downgrade');
      expect(r.status.value.issue, ConnectionIssue.tlsExpected);
      expect(r.status.value.message,
          'السيرفر لا يستخدم التشفير المتوقع — راجع إعداد TLS على السيرفر');
      expect(logs, hasLength(4), reason: 'one line per attempt');
      expect(logs.first, contains('reason=tls-expected-server-http'));
    });

    test('unpinned TLS client follows server to HTTP once (retry now)',
        () async {
      final probe = _FakeProbe(const SchemeProbeResult(ProbedScheme.http));
      var rediscovered = 0;
      final r = _recovery(probe, rediscover: () async {
        rediscovered++;
        return true;
      });
      final d = await r.onFailure(_handshake,
          host: 'h', port: 1, currentTls: true);
      expect(rediscovered, 1);
      expect(d.retryNow, isTrue);
      expect(d.delay, Duration.zero);
      expect(r.status.value.issue, ConnectionIssue.none);
    });

    test('http client, server now HTTPS: upgrades via rediscovery', () async {
      final probe =
          _FakeProbe(const SchemeProbeResult(ProbedScheme.https, 'ab:cd'));
      var rediscovered = 0;
      final r = _recovery(probe, rediscover: () async {
        rediscovered++;
        return true;
      });
      final d = await r.onFailure('HandshakeException: WRONG_VERSION_NUMBER',
          host: 'h', port: 1, currentTls: false);
      expect(rediscovered, 1);
      expect(d.retryNow, isTrue);
    });

    test('server certificate changed vs pin: banner, no rediscovery, backoff',
        () async {
      final probe =
          _FakeProbe(const SchemeProbeResult(ProbedScheme.https, 'dd:ee'));
      var rediscovered = 0;
      final r = _recovery(probe, pin: _pin, rediscover: () async {
        rediscovered++;
        return true;
      });
      final d = await r.onFailure(
          'HandshakeException: CERTIFICATE_VERIFY_FAILED',
          host: 'h',
          port: 1,
          currentTls: true);
      expect(rediscovered, 0);
      expect(d.retryNow, isFalse);
      expect(r.status.value.issue, ConnectionIssue.certChanged);
      expect(r.status.value.message, contains('شهادة'));
    });

    test('transient outage: no probing, backoff grows, recovery resets it',
        () async {
      final probe = _FakeProbe(const SchemeProbeResult(ProbedScheme.http));
      final r = _recovery(probe, pin: _pin);
      const err = 'SocketException: The semaphore timeout period has expired';
      final d1 = await r.onFailure(err,
          host: 'h', port: 1, currentTls: true);
      final d2 = await r.onFailure(err,
          host: 'h', port: 1, currentTls: true);
      expect([d1.delay.inSeconds, d2.delay.inSeconds], [1, 2]);
      expect(probe.calls, 0);
      expect(r.status.value.issue, ConnectionIssue.unreachable);
      r.onConnected();
      expect(r.status.value.issue, ConnectionIssue.none);
      final d3 = await r.onFailure(err,
          host: 'h', port: 1, currentTls: true);
      expect(d3.delay.inSeconds, 1);
    });

    test('a throwing probe is contained and still backs off', () async {
      final r = ConnectionRecovery(
        probe: _ThrowingProbe(),
        pinnedFingerprint: (_, _) => null,
        rediscover: () async => false,
        backoff: ReconnectBackoff(random: _FixedRandom(1.0)),
        log: (_) {},
      );
      final d = await r.onFailure(_handshake,
          host: 'h', port: 1, currentTls: true);
      expect(d.delay.inSeconds, 1);
    });
  });

  group('SocketSchemeProbe (real sockets)', () {
    test('detects a plain-HTTP server and an unreachable port', () async {
      final server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((req) => req.response
        ..write('{}')
        ..close());
      final res = await const SocketSchemeProbe().probe('127.0.0.1', server.port);
      expect(res.scheme, ProbedScheme.http);
      final port = server.port;
      await server.close(force: true);
      final gone = await const SocketSchemeProbe().probe('127.0.0.1', port);
      expect(gone.scheme, ProbedScheme.unreachable);
    });
  });

  group('WebSocketSyncClient against a restarting fake server', () {
    late List<Object> uncaught;
    setUp(() {
      HttpOverrides.global = null; // real sockets (flutter_test mocks HTTP)
      SharedPreferences.setMockInitialValues({});
      uncaught = [];
    });
    tearDown(() => WebSocketSyncClient.instance.disconnect());

    test(
        'reconnects with backoff after the server restarts, without an app '
        'restart and without unhandled errors', () async {
      await runZonedGuarded(() async {
        final ns = NetworkService.instance;
        ns.debugSetModeForTests(NetworkMode.client);
        var server = await _FakeWsServer.start(0);
        final port = server.port;
        ns.setServerAddress('127.0.0.1', port: port);

        final c = WebSocketSyncClient.instance;
        var drains = 0;
        final logs = <String>[];
        c.afterConnectOverride = () async => drains++;
        c.recoveryForTest = ConnectionRecovery(
          probe: const SocketSchemeProbe(),
          pinnedFingerprint: (_, _) => null,
          rediscover: () async => false,
          backoff: ReconnectBackoff(random: _FixedRandom(1.0), timeScale: 0.02),
          log: logs.add,
        );
        c.connect();
        await _until(() => c.connected.value);
        expect(drains, 1);

        // Server goes away: the live connection drops.
        await server.stop();
        await _until(() => !c.connected.value);
        // Stays down for several retry rounds (each used to be an unhandled
        // PLATFORM_ERROR), then comes back on the same port.
        await _until(() => logs.length >= 3);
        expect(logs.first, contains('attempt=1'));
        expect(logs.every((l) => l.contains('reason=')), isTrue);
        server = await _FakeWsServer.start(port);
        await _until(() => c.connected.value);
        expect(drains, 2, reason: 'outbox drain hook runs on every reconnect');
        expect(c.recovery.backoff.attempts, 0, reason: 'reset on success');
        expect(c.connectionStatus.value.issue, ConnectionIssue.none);

        c.disconnect();
        await server.stop();
      }, (e, s) => uncaught.add(e));
      expect(uncaught, isEmpty, reason: 'no unhandled async errors');
    }, timeout: const Timeout(Duration(seconds: 40)));

    test('handshake failure (HTTP server on a wss client) is handled and '
        'logged once per attempt', () async {
      await runZonedGuarded(() async {
        final ns = NetworkService.instance;
        ns.debugSetModeForTests(NetworkMode.client);
        final plain = await HttpServer.bind('127.0.0.1', 0);
        plain.listen((r) => r.response.close());
        ns.setServerAddress('https://127.0.0.1:${plain.port}');
        final c = WebSocketSyncClient.instance;
        final logs = <String>[];
        c.recoveryForTest = ConnectionRecovery(
          probe: const SocketSchemeProbe(),
          pinnedFingerprint: (_, _) => _pin, // device is TLS-pinned
          rediscover: () async => fail('pinned device must not rediscover'),
          backoff: ReconnectBackoff(random: _FixedRandom(1.0), timeScale: 0.02),
          log: logs.add,
        );
        c.connect();
        await _until(() => logs.length >= 2);
        expect(c.connectionStatus.value.issue, ConnectionIssue.tlsExpected);
        expect(logs.first, contains('tls-expected-server-http'));
        c.disconnect();
        await plain.close(force: true);
      }, (e, s) => uncaught.add(e));
      expect(uncaught, isEmpty);
    }, timeout: const Timeout(Duration(seconds: 40)));
  });

  testWidgets('ConnectionReasonLine shows the Arabic TLS reason only when set',
      (tester) async {
    final status = ValueNotifier(ConnectionStatus.ok);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: ConnectionReasonLine(status: status))));
    expect(find.byKey(const ValueKey('connection-reason')), findsNothing);
    status.value = const ConnectionStatus(
        ConnectionIssue.tlsExpected, kTlsExpectedMessage,
        attempt: 3);
    await tester.pump();
    expect(find.textContaining('راجع إعداد TLS على السيرفر'), findsOneWidget);
  });
}

class _ThrowingProbe implements SchemeProbe {
  @override
  Future<SchemeProbeResult> probe(String host, int port) =>
      throw StateError('boom');
}

/// A WebSocket server that really drops its upgraded sockets when stopped
/// (HttpServer.close(force: true) leaves detached WebSockets open).
class _FakeWsServer {
  _FakeWsServer._(this._server);
  final HttpServer _server;
  final List<WebSocket> _sockets = [];
  int get port => _server.port;

  static Future<_FakeWsServer> start(int port) async {
    final s = _FakeWsServer._(await HttpServer.bind('127.0.0.1', port));
    s._server.listen((req) async {
      if (req.uri.path == '/ws') {
        final ws = await WebSocketTransformer.upgrade(req);
        s._sockets.add(ws);
        ws.add(json.encode({'event': 'connected'}));
        ws.listen((_) {}, onError: (_) {});
      } else {
        req.response.close();
      }
    });
    return s;
  }

  Future<void> stop() async {
    for (final ws in _sockets) {
      await ws.close();
    }
    await _server.close(force: true);
  }
}
Future<void> _until(bool Function() cond,
    {Duration timeout = const Duration(seconds: 20)}) async {
  final end = DateTime.now().add(timeout);
  while (!cond()) {
    if (DateTime.now().isAfter(end)) fail('condition not reached in time');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
