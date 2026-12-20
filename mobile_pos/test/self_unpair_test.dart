// UNPAIR-1: 2026-12-20, manual unpair must notify the office before wiping.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';

void main() {
  for (final scenario in ['success', 'offline', 'timeout']) {
    testWidgets('manual unpair wipes after $scenario', (tester) async {
      final secrets = MemorySecretStore();
      await secrets.write('pos.url', 'https://example.test');
      await secrets.write('pos.fingerprint', 'fingerprint');
      await secrets.write('pos.deviceId', 'device');
      await secrets.write('pos.deviceToken', 'token');
      final transport = FakeTransport(TransportKind.lan, handler: (request) {
        expect(request.path, '/api/devices/self-revoke');
        expect(request.headers['authorization'], 'Bearer token');
        if (scenario == 'offline') throw ApiError.network(StateError('offline'));
        if (scenario == 'timeout') return Completer<ApiResponse>().future;
        return const ApiResponse(200, '{}');
      });
      final session = PosSession(secrets,
        clientFactory: (uri, fingerprint, credentials) => DeviceLanClient(
          transport: transport, headers: const ApiHeaderBuilder(appVersion: 'test'),
          kind: 'pos', credentials: credentials),
        holdsStoreFactory: (_) async => PosHoldsStore.memory(),
      );
      await session.restore();
      final unpair = session.unpair();
      await tester.pump(const Duration(seconds: 6));
      await unpair;
      expect(transport.requests, hasLength(1));
      expect(session.paired, isFalse);
      expect(await secrets.read('pos.deviceToken'), isNull);
    });
  }

  test('office revocation wipes without notifying office again', () async {
    final transport = FakeTransport(TransportKind.lan);
    final secrets = MemorySecretStore();
    final session = PosSession(secrets,
      clientFactory: (uri, fingerprint, credentials) => DeviceLanClient(
        transport: transport, headers: const ApiHeaderBuilder(appVersion: 'test'),
        kind: 'pos', credentials: credentials),
      holdsStoreFactory: (_) async => PosHoldsStore.memory(),
    );
    await session.handleRevoked();
    expect(transport.requests, isEmpty);
    expect(session.unpairNotice, isNotNull);
  });
}
