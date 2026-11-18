// S3 (admin_security_plan §5.1): the phone sends its device public key and
// bindProof at /manage/pair; the desktop's signed `admin.devices` snapshot is
// built and parsed by one shared codec.
import 'dart:convert';

import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:test/test.dart';

void main() {
  const desktopKey = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';

  CloudManageClient clientWith(FakeTransport t) => CloudManageClient(
    transport: t,
    headers: const ApiHeaderBuilder(appVersion: '0.2.0'),
  );

  FakeTransport pairTransport() => FakeTransport(
    TransportKind.cloud,
    handler: (r) => ApiResponse(
      200,
      jsonEncode({
        'deviceToken': 'tok',
        'deviceId': (r.body as Map)['deviceId'],
        'company': {'name': 'c', 'currency': 'JOD', 'decimals': 3},
        'desktopSigningKey': desktopKey,
      }),
    ),
  );

  group('ManageClient.pair device key', () {
    test('sends devicePublicKey and bindProof when given', () async {
      final t = pairTransport();
      await clientWith(t).pair(
        code: 'abcdefgh',
        deviceId: 'd1',
        deviceName: 'Pixel',
        appVersion: '0.2.0',
        devicePublicKey: 'PUB',
        bindProof: 'PROOF',
      );
      final body = t.requests.single.body as Map;
      expect(body['devicePublicKey'], 'PUB');
      expect(body['bindProof'], 'PROOF');
    });

    test('omits both fields for a v1 pairing (backward compatible)', () async {
      final t = pairTransport();
      await clientWith(t).pair(code: 'abcdefgh', deviceId: 'd1', deviceName: 'Pixel', appVersion: '0.2.0');
      final body = t.requests.single.body as Map;
      expect(body.containsKey('devicePublicKey'), isFalse);
      expect(body.containsKey('bindProof'), isFalse);
    });

    test('manual pairing sends the key without a proof', () async {
      final t = pairTransport();
      await clientWith(t).pair(
        code: 'abcdefgh',
        deviceId: 'd1',
        deviceName: 'Pixel',
        appVersion: '0.2.0',
        devicePublicKey: 'PUB',
      );
      final body = t.requests.single.body as Map;
      expect(body['devicePublicKey'], 'PUB');
      expect(body.containsKey('bindProof'), isFalse);
    });
  });

  group('AdminDevicesSnapshot', () {
    late PayloadSigner desktop;
    late PayloadVerifier verifier;
    final at = DateTime.utc(2026, 11, 17, 10);

    setUp(() async {
      desktop = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => i + 1));
      verifier = PayloadVerifier.fromBase64(await desktop.publicKeyBase64());
    });

    Future<SignedPayload> built(List<AdminDeviceEntry> devices, {List<String>? capabilities}) async {
      final raw = await AdminDevicesSnapshot.build(
        desktop,
        asOf: at,
        devices: devices,
        capabilities: capabilities ?? const [AdminCapabilities.commandsV2],
      );
      return SignedPayload.fromJson(jsonDecode(jsonEncode(raw)) as Map<String, Object?>);
    }

    test('is a signed admin.devices/all snapshot that verifies against the desktop key', () async {
      final item = await built([AdminDeviceEntry(deviceId: 'd1', fingerprint: 'AAAA BBBB', verifiedAt: 1700000000000)]);
      expect(item.kind, SnapshotKinds.adminDevices);
      expect(item.scope, 'all');
      expect(await verifySnapshot(item, verifier), isTrue);
    });

    test('round-trips devices and capabilities', () async {
      final item = await built([
        AdminDeviceEntry(deviceId: 'd1', fingerprint: 'AAAA BBBB', verifiedAt: 1700000000000),
        AdminDeviceEntry(deviceId: 'd2', fingerprint: 'CCCC DDDD', verifiedAt: 1700000001000),
      ]);
      final parsed = AdminDevicesSnapshot.fromPayload(item.payload);
      expect(parsed.devices.map((d) => d.deviceId), ['d1', 'd2']);
      expect(parsed.commandsV2, isTrue);
      expect(parsed.isVerified('d1', 'AAAA BBBB'), isTrue);
      expect(parsed.isVerified('d1', 'CCCC DDDD'), isFalse, reason: 'a different key is not the verified one');
      expect(parsed.isVerified('d3', 'AAAA BBBB'), isFalse);
    });

    test('no commands.v2 capability → commandsV2 false', () async {
      final item = await built(const [], capabilities: const []);
      expect(AdminDevicesSnapshot.fromPayload(item.payload).commandsV2, isFalse);
    });

    test('a tampered device list fails verification', () async {
      final item = await built([AdminDeviceEntry(deviceId: 'd1', fingerprint: 'AAAA BBBB', verifiedAt: 1)]);
      final forged = Map<String, Object?>.from(item.payload as Map)
        ..['devices'] = [
          {'deviceId': 'evil', 'fingerprint': 'EEEE FFFF', 'verifiedAt': 1},
        ];
      final tampered = SignedPayload(
        kind: item.kind,
        scope: item.scope,
        asOf: item.asOf,
        payload: forged,
        signature: item.signature,
      );
      expect(await verifySnapshot(tampered, verifier), isFalse);
    });

    test('malformed payloads are rejected, never half-parsed', () {
      for (final bad in <Object?>[
        null,
        'x',
        {'devices': 'no', 'capabilities': <Object?>[]},
        {'devices': <Object?>[], 'capabilities': 'no'},
        {
          'devices': [
            {'deviceId': 1, 'fingerprint': 'A', 'verifiedAt': 1},
          ],
          'capabilities': <Object?>[],
        },
        {
          'devices': [
            {'deviceId': 'd', 'fingerprint': 'A'},
          ],
          'capabilities': <Object?>[],
        },
      ]) {
        expect(() => AdminDevicesSnapshot.fromPayload(bad), throwsFormatException, reason: '$bad');
      }
    });
  });
}
