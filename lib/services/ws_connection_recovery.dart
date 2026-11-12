// Client/mirror connection recovery policy (defect: client could not recover
// after the server restarted with a different transport).
//
// Pure, injectable logic — no NetworkService import — so it is unit-testable
// with a fake server:
//  * [ReconnectBackoff]  1,2,4,8,15,30 s (cap) with downward jitter.
//  * [ConnectionRecovery] classifies a failed connect, probes the server's
//    real scheme and decides: retry now on the other scheme (only when the
//    pairing/TLS policy allows), or back off and show an Arabic reason.
//
// Security: a device that pinned a TLS fingerprint NEVER follows the server
// to plain HTTP. It shows [kTlsExpectedMessage] and keeps retrying.
import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'tls_trust.dart';

const String kTlsExpectedMessage =
    'السيرفر لا يستخدم التشفير المتوقع — راجع إعداد TLS على السيرفر';
const String kCertChangedMessage =
    'شهادة أمان السيرفر تغيّرت — أعد اقتران الجهاز أو راجع إعداد TLS على السيرفر';
const String kServerUnreachableMessage =
    'السيرفر غير متاح — تتم إعادة المحاولة تلقائياً';

/// Exponential backoff 1,2,4,8,15,30 s (30 s cap). Jitter only shortens a
/// delay (x0.8..1.0) so the documented cap is never exceeded.
class ReconnectBackoff {
  ReconnectBackoff({Random? random, this.timeScale = 1.0})
      : _random = random ?? Random();

  /// Multiplier applied to every delay (tests use a tiny value).
  final double timeScale;

  static const List<int> schedule = [1, 2, 4, 8, 15, 30];
  final Random _random;
  int _attempts = 0;

  int get attempts => _attempts;

  /// Base (un-jittered) delay for the 1-based [attempt].
  static int baseSeconds(int attempt) =>
      schedule[min(max(attempt, 1), schedule.length) - 1];

  Duration next() {
    final base = baseSeconds(++_attempts);
    final factor = 0.8 + 0.2 * _random.nextDouble();
    return Duration(milliseconds: (base * 1000 * factor * timeScale).round());
  }

  void reset() => _attempts = 0;
}

enum ConnectionIssue { none, unreachable, tlsExpected, certChanged }

@immutable
class ConnectionStatus {
  const ConnectionStatus(this.issue, this.message, {this.attempt = 0});
  static const ok = ConnectionStatus(ConnectionIssue.none, '');
  final ConnectionIssue issue;

  /// Arabic, operator-facing reason ('' when healthy).
  final String message;
  final int attempt;
}

enum ProbedScheme { http, https, unreachable }

class SchemeProbeResult {
  const SchemeProbeResult(this.scheme, [this.fingerprint]);
  final ProbedScheme scheme;
  final String? fingerprint;
}

abstract class SchemeProbe {
  Future<SchemeProbeResult> probe(String host, int port);
}

/// Real probe: a bare TLS handshake (certificate captured, nothing sent) and,
/// failing that, a plain HTTP request line. No credentials are ever sent.
class SocketSchemeProbe implements SchemeProbe {
  const SocketSchemeProbe();
  static const _timeout = Duration(seconds: 3);

  @override
  Future<SchemeProbeResult> probe(String host, int port) async {
    try {
      String? fp;
      final s = await SecureSocket.connect(host, port,
          timeout: _timeout, onBadCertificate: (_) => true);
      final cert = s.peerCertificate;
      if (cert != null) fp = TlsTrust.fingerprintOfDer(cert.der);
      s.destroy();
      return SchemeProbeResult(ProbedScheme.https, fp);
    } catch (_) {}
    try {
      final s = await Socket.connect(host, port, timeout: _timeout);
      s.write('GET /api/health HTTP/1.0\r\n\r\n');
      final first = await s.first.timeout(_timeout);
      s.destroy();
      if (String.fromCharCodes(first.take(5)) == 'HTTP/') {
        return const SchemeProbeResult(ProbedScheme.http);
      }
    } catch (_) {}
    return const SchemeProbeResult(ProbedScheme.unreachable);
  }
}

class RecoveryDecision {
  const RecoveryDecision(this.delay, {this.retryNow = false});
  final Duration delay;
  final bool retryNow;
}

class ConnectionRecovery {
  ConnectionRecovery({
    required this.probe,
    required this.pinnedFingerprint,
    required this.rediscover,
    ReconnectBackoff? backoff,
    void Function(String line)? log,
  })  : backoff = backoff ?? ReconnectBackoff(),
        _log = log ?? ((l) => debugPrint(l));

  final SchemeProbe probe;

  /// Pinned (paired) TLS fingerprint for host:port, or null when unpinned.
  final String? Function(String host, int port) pinnedFingerprint;

  /// Re-reads /api/health and adopts the server scheme. Returns true when the
  /// stored scheme changed. Must itself refuse a pinned TLS→HTTP downgrade.
  final Future<bool> Function() rediscover;
  final ReconnectBackoff backoff;
  final void Function(String) _log;
  final ValueNotifier<ConnectionStatus> status =
      ValueNotifier(ConnectionStatus.ok);

  static bool isTransportOnly(Object e) {
    final s = e.toString();
    return !s.contains('Handshake') &&
        !s.contains('Tls') &&
        !s.contains('Certificate') &&
        !s.contains('not upgraded') &&
        (s.contains('SocketException') ||
            s.contains('TimeoutException') ||
            s.contains('Connection refused'));
  }

  void onConnected() {
    backoff.reset();
    status.value = ConnectionStatus.ok;
  }

  /// One concise log line per attempt; never throws.
  Future<RecoveryDecision> onFailure(
    Object error, {
    required String host,
    required int port,
    required bool currentTls,
  }) async {
    var issue = ConnectionIssue.unreachable;
    var message = kServerUnreachableMessage;
    var retryNow = false;
    var reason = 'transport';
    try {
      if (!isTransportOnly(error)) {
        final p = await probe.probe(host, port);
        final pin = pinnedFingerprint(host, port);
        reason = 'handshake/${p.scheme.name}';
        final changed = pin != null &&
            p.scheme == ProbedScheme.https &&
            p.fingerprint != null &&
            p.fingerprint != pin.toLowerCase();
        if (changed) {
          issue = ConnectionIssue.certChanged;
          message = kCertChangedMessage;
          reason = 'cert-changed';
        } else if (p.scheme == ProbedScheme.http && currentTls) {
          if (pin != null) {
            issue = ConnectionIssue.tlsExpected;
            message = kTlsExpectedMessage;
            reason = 'tls-expected-server-http';
          } else {
            retryNow = await rediscover();
          }
        } else if (p.scheme == ProbedScheme.https && !currentTls) {
          retryNow = await rediscover(); // upgrade is always safe
        }
        if (retryNow) {
          issue = ConnectionIssue.none;
          message = '';
          reason = 'scheme-switched';
        }
      }
    } catch (e) {
      reason = 'probe-failed:$e';
    }
    final delay = retryNow ? Duration.zero : backoff.next();
    status.value = ConnectionStatus(issue, message, attempt: backoff.attempts);
    _log('attempt=${backoff.attempts} reason=$reason '
        'error=${error.runtimeType} retryIn=${delay.inMilliseconds}ms');
    return RecoveryDecision(delay, retryNow: retryNow);
  }
}

/// Whether `testServerConnection` may probe the plain-HTTP scheme after the
/// stored scheme was TLS. A host with a pinned fingerprint must stay on TLS.
bool allowSchemeProbe({
  required bool probeTls,
  required bool storedTls,
  required bool hostPinned,
}) =>
    probeTls || !storedTls || !hostPinned;
