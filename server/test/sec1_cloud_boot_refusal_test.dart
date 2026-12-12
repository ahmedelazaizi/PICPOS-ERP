// SEC-1 (ن-55): the cloud server refuses to boot on an unsafe configuration.
//
// Process level (the real `bin/server.dart`, no database needed: every refusal
// happens BEFORE the first connection attempt):
//   1. no DB_PASSWORD                               -> exit 78 + FATAL
//   2. PICPOS_ALLOW_DEV_DEFAULTS=true off-loopback  -> exit 78 + FATAL
//      (and together with DB_SSL=true)
//   3. TOKEN_SECRET missing / shorter than 32       -> exit 78 + FATAL
// Pass controls: a complete configuration, and local dev defaults, are accepted
// (the process goes on to its first database attempt; it is then stopped).
// Config level: the getters behind those refusals.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';

const _secret32 = 'sec1-token-secret-0123456789abcd'; // exactly 32 chars
const _dbAttempt = 'waiting for database';

/// Every variable the configuration reads, neutralised, so the developer's own
/// environment cannot leak into the child process. The database points at a
/// closed local port: an accepted configuration fails fast on the connection.
const _neutral = <String, String>{
  'DB_PASSWORD': '',
  'PICPOS_ALLOW_DEV_DEFAULTS': '',
  'TOKEN_SECRET': '',
  'BIND_ADDRESS': '',
  'DB_SSL': '',
  'ADMIN_KEY': '',
  'ALLOW_WEAK_ADMIN_KEY': '',
  'TLS_CERT_FILE': '',
  'TLS_KEY_FILE': '',
  'SEED_DEMO': '',
  'DB_HOST': '127.0.0.1',
  'DB_PORT': '1',
  'PORT': '0',
};

/// Boots the server with [env]. Returns its exit code (null when it was still
/// running at its first database attempt and had to be stopped) and its stderr.
Future<({int? exitCode, String stderr})> _boot(Map<String, String> env) async {
  final p = await Process.start(
    Platform.resolvedExecutable,
    ['bin/server.dart'],
    environment: {..._neutral, ...env},
  );
  final err = StringBuffer();
  final reachedDb = Completer<void>();
  final errDone = p.stderr.transform(utf8.decoder).listen((chunk) {
    err.write(chunk);
    if (!reachedDb.isCompleted && err.toString().contains(_dbAttempt)) {
      reachedDb.complete();
    }
  }).asFuture<void>();
  unawaited(p.stdout.drain<void>());
  int? code;
  await Future.any([
    p.exitCode.then((c) => code = c),
    reachedDb.future,
    Future<void>.delayed(const Duration(seconds: 150)),
  ]);
  if (code == null) {
    p.kill();
    await p.exitCode;
  }
  await errDone.timeout(const Duration(seconds: 10), onTimeout: () {});
  return (exitCode: code, stderr: err.toString());
}

void _expectRefused(({int? exitCode, String stderr}) r, String names) {
  expect(r.exitCode, 78, reason: r.stderr);
  expect(r.stderr, contains('[config] FATAL:'));
  expect(r.stderr, contains(names));
  expect(r.stderr, isNot(contains(_dbAttempt)),
      reason: 'the refusal must come before any database attempt');
}

void main() {
  group('process: refused boots', () {
    test('no DB_PASSWORD: exit 78 and FATAL before any connection', () async {
      _expectRefused(await _boot({'TOKEN_SECRET': _secret32}), 'DB_PASSWORD');
    }, timeout: const Timeout(Duration(minutes: 4)));

    test('dev flag while bound off the local machine: exit 78', () async {
      // Default bind = every interface.
      _expectRefused(await _boot({'PICPOS_ALLOW_DEV_DEFAULTS': 'true'}),
          'PICPOS_ALLOW_DEV_DEFAULTS');
      // Even with every secret set: the flag itself is the problem.
      _expectRefused(
          await _boot({
            'PICPOS_ALLOW_DEV_DEFAULTS': 'true',
            'BIND_ADDRESS': '0.0.0.0',
            'DB_PASSWORD': 'explicit-value',
            'TOKEN_SECRET': _secret32,
          }),
          'PICPOS_ALLOW_DEV_DEFAULTS');
    }, timeout: const Timeout(Duration(minutes: 6)));

    test('dev flag with an encrypted database connection: exit 78', () async {
      _expectRefused(
          await _boot({
            'PICPOS_ALLOW_DEV_DEFAULTS': 'true',
            'BIND_ADDRESS': '127.0.0.1',
            'DB_SSL': 'true',
          }),
          'DB_SSL');
    }, timeout: const Timeout(Duration(minutes: 4)));

    test('TOKEN_SECRET shorter than 32, or missing: exit 78', () async {
      _expectRefused(
          await _boot({
            'DB_PASSWORD': 'explicit-value',
            'TOKEN_SECRET': _secret32.substring(1), // 31 chars
          }),
          'TOKEN_SECRET');
      _expectRefused(
          await _boot({'DB_PASSWORD': 'explicit-value'}), 'TOKEN_SECRET');
    }, timeout: const Timeout(Duration(minutes: 6)));
  });

  group('process: accepted configurations go on to the database', () {
    test('a complete configuration is not refused', () async {
      final r = await _boot({
        'DB_PASSWORD': 'explicit-value',
        'TOKEN_SECRET': _secret32,
      });
      expect(r.exitCode, isNot(78), reason: r.stderr);
      expect(r.stderr, isNot(contains('FATAL')));
      expect(r.stderr, contains(_dbAttempt));
    }, timeout: const Timeout(Duration(minutes: 4)));

    test('local dev defaults (loopback bind) are still allowed', () async {
      final r = await _boot({
        'PICPOS_ALLOW_DEV_DEFAULTS': 'true',
        'BIND_ADDRESS': '127.0.0.1',
      });
      expect(r.exitCode, isNot(78), reason: r.stderr);
      expect(r.stderr, isNot(contains('FATAL')));
      expect(r.stderr, contains('LOCAL DEV ONLY'));
      expect(r.stderr, contains(_dbAttempt));
    }, timeout: const Timeout(Duration(minutes: 4)));
  });

  group('CloudConfig: dev defaults', () {
    test('refused off the local machine and with DB_SSL', () {
      expect(CloudConfig({}).devDefaultsProblem, isNull);
      expect(CloudConfig({'PICPOS_ALLOW_DEV_DEFAULTS': 'true'}).devDefaultsProblem,
          contains('BIND_ADDRESS'));
      for (final bind in ['0.0.0.0', '192.168.1.10', '10.0.0.5']) {
        final c = CloudConfig({'PICPOS_ALLOW_DEV_DEFAULTS': 'true', 'BIND_ADDRESS': bind});
        expect(c.devDefaultsProblem, isNotNull, reason: bind);
        expect(c.devDefaultsActive, isFalse, reason: bind);
        expect(() => c.dbPassword, throwsStateError, reason: bind);
        expect(() => c.tokenSecret, throwsStateError, reason: bind);
      }
      final ssl = CloudConfig({
        'PICPOS_ALLOW_DEV_DEFAULTS': 'true',
        'BIND_ADDRESS': '127.0.0.1',
        'DB_SSL': 'true',
      });
      expect(ssl.devDefaultsProblem, contains('DB_SSL'));
      expect(() => ssl.dbPassword, throwsStateError);
    });

    test('allowed on loopback only', () {
      for (final bind in ['127.0.0.1', '::1']) {
        final c = CloudConfig({'PICPOS_ALLOW_DEV_DEFAULTS': 'true', 'BIND_ADDRESS': bind});
        expect(c.devDefaultsProblem, isNull, reason: bind);
        expect(c.devDefaultsActive, isTrue, reason: bind);
        expect(c.dbPassword, isNotEmpty, reason: bind);
        expect(c.tokenSecret.length, greaterThanOrEqualTo(32), reason: bind);
      }
    });
  });

  group('CloudConfig: TOKEN_SECRET', () {
    test('missing or short is a startup error, never a silent random key', () {
      expect(CloudConfig({}).tokenSecretProblem, contains('TOKEN_SECRET is missing'));
      expect(CloudConfig({'TOKEN_SECRET': ''}).tokenSecretProblem, isNotNull);
      final short = CloudConfig({'TOKEN_SECRET': 'x' * 31});
      expect(short.tokenSecretProblem, contains('too short (31 chars)'));
      expect(() => short.tokenSecret, throwsStateError);
      expect(() => CloudConfig({}).tokenSecret, throwsStateError);
    });

    test('32 characters or more is returned as is', () {
      final c = CloudConfig({'TOKEN_SECRET': 'x' * 32});
      expect(c.tokenSecretProblem, isNull);
      expect(c.tokenSecret, 'x' * 32);
      expect(CloudConfig({'TOKEN_SECRET': _secret32}).tokenSecret, _secret32);
    });
  });
}
