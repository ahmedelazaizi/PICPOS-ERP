import 'package:picpos_cloud/picpos_cloud.dart';
import 'package:test/test.dart';

/// Fail-closed DB password: no hard-coded fallback unless dev defaults are
/// explicitly enabled by `PICPOS_ALLOW_DEV_DEFAULTS=true` on a local-only
/// process (SEC-1: the flag is refused when the server binds off loopback).
void main() {
  group('CloudConfig.dbPassword', () {
    test('missing DB_PASSWORD throws', () {
      expect(() => CloudConfig({}).dbPassword, throwsStateError);
    });

    test('empty DB_PASSWORD throws', () {
      expect(() => CloudConfig({'DB_PASSWORD': ''}).dbPassword, throwsStateError);
    });

    test('error message names both variables', () {
      expect(
        () => CloudConfig({}).dbPassword,
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          allOf(contains('DB_PASSWORD'), contains('PICPOS_ALLOW_DEV_DEFAULTS')),
        )),
      );
    });

    test('provided DB_PASSWORD is returned', () {
      expect(CloudConfig({'DB_PASSWORD': 'explicit-value'}).dbPassword, 'explicit-value');
    });

    test('explicit dev mode allows a placeholder', () {
      final c = CloudConfig({'PICPOS_ALLOW_DEV_DEFAULTS': 'true', 'BIND_ADDRESS': '127.0.0.1'});
      expect(c.allowDevDefaults, isTrue);
      expect(c.dbPassword, isNotEmpty);
    });

    test('dev mode off the local machine gives no placeholder', () {
      final c = CloudConfig({'PICPOS_ALLOW_DEV_DEFAULTS': 'true'});
      expect(c.allowDevDefaults, isTrue);
      expect(() => c.dbPassword, throwsStateError);
    });

    test('dev mode does not override an explicit password', () {
      final c = CloudConfig({'PICPOS_ALLOW_DEV_DEFAULTS': 'true', 'DB_PASSWORD': 'explicit-value'});
      expect(c.dbPassword, 'explicit-value');
    });

    test('dev mode only for the exact value true', () {
      for (final v in ['1', 'TRUE', 'yes', '']) {
        expect(() => CloudConfig({'PICPOS_ALLOW_DEV_DEFAULTS': v}).dbPassword, throwsStateError, reason: v);
      }
    });
  });
}
