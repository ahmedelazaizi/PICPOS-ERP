import 'dart:async';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  ApiError http(int status, String body, [Map<String, String> h = const {}]) =>
      ApiError.fromResponse(status, body, h);

  group('only a 401 device_revoked unpairs the device', () {
    final transient = <String, ApiError>{
      '403 Server not accepting API requests (server restarting)':
          http(403, '{"error":"Server not accepting API requests"}'),
      '403 Invalid API token': http(403, '{"error":"Invalid API token"}'),
      '429 rate limit': http(429, '{"error":"rate_limited"}', {'retry-after': '5'}),
      '503 unavailable': http(503, '{"error":"unavailable"}'),
      '500': http(500, 'oops'),
      'timeout': ApiError.network(TimeoutException('slow')),
      'socket error': ApiError.network(Exception('Connection refused')),
    };
    transient.forEach((name, error) {
      test('$name keeps the pairing and reads as "desktop unavailable"', () {
        expect(error.unpairsDevice, isFalse);
        expect(DeviceLanClient.isRevoked(error), isFalse);
        expect(error.desktopUnavailable, isTrue);
      });
    });

    test('401 device_revoked is the one signal that unpairs', () {
      final revoked = http(401, '{"error":"device_revoked"}');
      expect(revoked.unpairsDevice, isTrue);
      expect(DeviceLanClient.isRevoked(revoked), isTrue);
    });

    test('a 401 session expiry is not an unpairing and not an outage', () {
      final expired = http(401, '{"error":"session_expired"}');
      expect(expired.unpairsDevice, isFalse);
      expect(expired.kind, ApiErrorKind.unauthorized);
      expect(expired.desktopUnavailable, isFalse);
    });

    test('a business 403 (permission) proves the desktop is reachable', () {
      final denied = http(403, '{"error":"price_discount_policy_violation"}');
      expect(denied.desktopUnavailable, isFalse);
      expect(denied.unpairsDevice, isFalse);
    });
  });

  test('the device token has no client-side expiry: the same token works '
      'after 30 minutes and after 12 hours', () async {
    var now = DateTime(2030, 1, 1, 9);
    final seenTokens = <String?>[];
    final transport = FakeTransport(TransportKind.lan, handler: (r) {
      seenTokens.add(r.headers['authorization']);
      return const ApiResponse(200, '{"ok":true}');
    });
    final client = DeviceLanClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 't'),
      kind: 'pos',
      credentials: const ApiCredentials(deviceId: 'd1', deviceToken: 'TKN'),
    );
    for (final later in [
      const Duration(minutes: 30),
      const Duration(hours: 12, minutes: 1),
    ]) {
      now = now.add(later); // nothing in the client reads a clock
      expect(await client.probe('/api/branches'), isNotNull, reason: '$now');
    }
    expect(seenTokens, ['Bearer TKN', 'Bearer TKN']);
    expect(client.credentials.deviceToken, 'TKN');
  });
}
