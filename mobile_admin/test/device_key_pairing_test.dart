// S3 (admin_security_plan §5.1.2, §5.1.5): the phone generates its Ed25519
// device key at pairing, proves it with the QR's `bind`, keeps the seed only
// after a successful pairing, wipes it with the device, and shows «موثَّق» only
// when the DESKTOP-signed `admin.devices` snapshot lists this exact key.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/app.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

void main() {
  setUpAll(loadTestFonts);

  late PayloadSigner desktop;
  late String desktopKey;
  late FakeTransport transport;
  late MemorySecretStore secrets;
  late List<Map<String, Object?>> snapshotItems;
  var pairStatus = 200;

  const code = 'ABCDEFGH';
  final bind = newPairingBind();

  PairingOffer qrOffer({String? withBind, String? key}) => PairingOffer(
    cloudUrl: Uri.parse('https://cloud.example'),
    code: code,
    desktopSigningKey: key ?? desktopKey,
    bind: withBind ?? bind,
  );

  AdminSession newSession() => AdminSession(
    secrets,
    clientFactory: (url, credentials) => CloudManageClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: '0.1.0'),
      credentials: credentials,
    ),
  );

  Map<String, Object?> pairBody() => transport.requests.firstWhere((r) => r.path == '/manage/pair').body as Map<String, Object?>;

  setUp(() async {
    desktop = await PayloadSigner.fromSeed(List<int>.generate(32, (i) => i + 10));
    desktopKey = await desktop.publicKeyBase64();
    secrets = MemorySecretStore();
    snapshotItems = [];
    pairStatus = 200;
    transport = FakeTransport(
      TransportKind.cloud,
      handler: (r) {
        switch ('${r.method} ${r.path}') {
          case 'POST /manage/pair':
            if (pairStatus != 200) return ApiResponse(pairStatus, '{"error":"invalid_code"}');
            return ApiResponse(
              200,
              jsonEncode({
                'deviceToken': 'device-secret',
                'deviceId': (r.body as Map)['deviceId'],
                'desktopSigningKey': desktopKey,
                'company': {'name': 'Shop', 'currency': 'JOD', 'decimals': 3},
              }),
            );
          case 'POST /manage/login':
            return const ApiResponse(
              200,
              '{"sessionToken":"s","expiresAt":"2027-02-01T20:00:00.000Z","user":{"globalId":"u1","username":"owner"}}',
            );
          case 'GET /manage/snapshots':
            return ApiResponse(200, jsonEncode({'items': snapshotItems}));
          case 'POST /manage/unpair':
            return const ApiResponse(204, '');
        }
        return const ApiResponse(404, '{"error":"not_found"}');
      },
    );
  });

  group('device key at pairing', () {
    test('QR v2: sends the device public key and a bindProof the desktop can verify', () async {
      final session = newSession();
      await session.pair(qrOffer());
      final body = pairBody();
      final pub = body['devicePublicKey'] as String;
      final deviceId = body['deviceId'] as String;
      expect(base64.decode(pub), hasLength(32));
      expect(
        verifyBindProof(
          proof: body['bindProof'] as String,
          bind: bind,
          deviceId: deviceId,
          devicePublicKey: pub,
          cloudCode: code,
        ),
        isTrue,
      );
      // The seed behind that key is stored, and signs for exactly that key.
      final seed = base64.decode(secrets.values[AdminSession.deviceSeedKey]!);
      expect(await (await PayloadSigner.fromSeed(seed)).publicKeyBase64(), pub);
      expect(session.deviceFingerprint, await signingKeyFingerprint(pub));
    });

    test('the bind itself is never sent to the cloud', () async {
      await newSession().pair(qrOffer());
      final wire = jsonEncode(transport.requests.map((r) => [r.path, r.body, r.headers, r.query]).toList());
      expect(wire, isNot(contains(bind)));
    });

    test('manual pairing: key without proof (the desktop will ask for a fingerprint confirmation)', () async {
      final session = newSession();
      await session.pair(
        PairingOffer.manual(url: 'https://cloud.example', code: code),
        confirmKey: (_) async => true,
      );
      final body = pairBody();
      expect(body['devicePublicKey'], isA<String>());
      expect(body.containsKey('bindProof'), isFalse);
      expect(session.deviceFingerprint, isNotNull);
    });

    test('a v1 QR (no bind) behaves like manual: key, no proof', () async {
      await newSession().pair(
        PairingOffer(cloudUrl: Uri.parse('https://cloud.example'), code: code, desktopSigningKey: desktopKey),
      );
      expect(pairBody().containsKey('bindProof'), isFalse);
      expect(pairBody()['devicePublicKey'], isA<String>());
    });

    test('every pairing generates a fresh key', () async {
      final a = newSession();
      await a.pair(qrOffer());
      final first = pairBody()['devicePublicKey'];
      transport.requests.clear();
      await a.wipe();
      await newSession().pair(qrOffer());
      expect(pairBody()['devicePublicKey'], isNot(first));
    });

    test('a failed pairing stores no device seed', () async {
      pairStatus = 401;
      final session = newSession();
      await expectLater(session.pair(qrOffer()), throwsA(isA<ApiError>()));
      expect(secrets.values.containsKey(AdminSession.deviceSeedKey), isFalse);
      expect(session.deviceFingerprint, isNull);
    });

    test('a desktop-key mismatch (cloud swapped it) stores no seed and undoes the pairing', () async {
      final other = await (await PayloadSigner.fromSeed(List<int>.filled(32, 3))).publicKeyBase64();
      final session = newSession();
      await expectLater(
        session.pair(qrOffer(key: other)),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'desktop_signing_key_mismatch')),
      );
      expect(secrets.values.containsKey(AdminSession.deviceSeedKey), isFalse);
      expect(transport.requests.any((r) => r.path == '/manage/unpair'), isTrue);
    });

    test('an unconfirmed manual key stores no seed', () async {
      final session = newSession();
      await expectLater(
        session.pair(PairingOffer.manual(url: 'https://cloud.example', code: code), confirmKey: (_) async => false),
        throwsA(isA<FormatException>()),
      );
      expect(secrets.values.containsKey(AdminSession.deviceSeedKey), isFalse);
    });

    test('restore recomputes the fingerprint from the stored seed', () async {
      final first = newSession();
      await first.pair(qrOffer());
      final restored = newSession();
      await restored.restore();
      expect(restored.deviceFingerprint, first.deviceFingerprint);
    });

    test('wipe removes the seed and the fingerprint', () async {
      final session = newSession();
      await session.pair(qrOffer());
      await session.wipe();
      expect(secrets.values.containsKey(AdminSession.deviceSeedKey), isFalse);
      expect(session.deviceFingerprint, isNull);
    });

    test('unpairAndWipe also removes the seed', () async {
      final session = newSession();
      await session.pair(qrOffer());
      await session.unpairAndWipe();
      expect(secrets.values.containsKey(AdminSession.deviceSeedKey), isFalse);
    });
  });

  group('settings page', () {
    Future<void> openSettings(WidgetTester tester, AdminSession session) async {
      setSurface(tester, kPhone);
      await tester.pumpWidget(PicPosAdminApp(settings: PicPosAppSettings(), session: session, startInShell: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('المزيد'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الإعدادات').last);
      await tester.pumpAndSettle();
    }

    testWidgets('shows the fingerprint and waits for the office computer until verified', (tester) async {
      final session = newSession();
      await session.pair(qrOffer());
      await session.login('owner', 'pw');
      await openSettings(tester, session);
      final shown = tester.widget<SelectableText>(find.byKey(const Key('settings.deviceFingerprint'))).data;
      expect(shown, session.deviceFingerprint);
      expect(find.byKey(const Key('settings.deviceKeyStatus')), findsOneWidget);
      expect(find.textContaining('بانتظار توثيق جهاز المكتب'), findsOneWidget);
      expect(find.textContaining('موثَّق من جهاز المكتب'), findsNothing);
    });

    testWidgets('says «موثَّق من جهاز المكتب» once the signed list names this key', (tester) async {
      final session = newSession();
      await session.pair(qrOffer());
      final id = pairBody()['deviceId'] as String;
      snapshotItems = [
        await AdminDevicesSnapshot.build(
          desktop,
          asOf: DateTime.now().toUtc(),
          devices: [AdminDeviceEntry(deviceId: id, fingerprint: session.deviceFingerprint!, verifiedAt: 1)],
        ),
      ];
      await session.login('owner', 'pw');
      await openSettings(tester, session);
      expect(find.textContaining('موثَّق من جهاز المكتب'), findsOneWidget);
      expect(find.textContaining('بانتظار توثيق جهاز المكتب'), findsNothing);
    });
  });

  group('«موثَّق» comes only from the desktop-signed admin.devices snapshot', () {
    Future<Map<String, Object?>> signedDevices(
      List<AdminDeviceEntry> devices, {
      PayloadSigner? signer,
      List<String> capabilities = const [AdminCapabilities.commandsV2],
    }) => AdminDevicesSnapshot.build(
      signer ?? desktop,
      asOf: DateTime.now().toUtc(),
      devices: devices,
      capabilities: capabilities,
    );

    Future<AdminSession> loggedIn() async {
      final session = newSession();
      await session.pair(qrOffer());
      await session.login('owner', 'pw');
      return session;
    }

    test('not verified before any snapshot exists', () async {
      final session = await loggedIn();
      expect(session.deviceVerified, isFalse);
      expect(session.commandsV2, isFalse);
    });

    test('verified when the desktop lists this device id and key fingerprint', () async {
      final session = newSession();
      await session.pair(qrOffer());
      final id = pairBody()['deviceId'] as String;
      snapshotItems = [
        await signedDevices([AdminDeviceEntry(deviceId: id, fingerprint: session.deviceFingerprint!, verifiedAt: 1)]),
      ];
      await session.login('owner', 'pw');
      expect(session.deviceVerified, isTrue);
      expect(session.commandsV2, isTrue);
    });

    test('verified device on a desktop without commands.v2 → verified but not commandsV2', () async {
      final session = newSession();
      await session.pair(qrOffer());
      final id = pairBody()['deviceId'] as String;
      snapshotItems = [
        await signedDevices(
          [AdminDeviceEntry(deviceId: id, fingerprint: session.deviceFingerprint!, verifiedAt: 1)],
          capabilities: const [],
        ),
      ];
      await session.login('owner', 'pw');
      expect(session.deviceVerified, isTrue);
      expect(session.commandsV2, isFalse);
    });

    test('same device id but another key fingerprint is NOT verified', () async {
      final session = newSession();
      await session.pair(qrOffer());
      final id = pairBody()['deviceId'] as String;
      snapshotItems = [
        await signedDevices([AdminDeviceEntry(deviceId: id, fingerprint: 'AAAA BBBB CCCC DDDD', verifiedAt: 1)]),
      ];
      await session.login('owner', 'pw');
      expect(session.deviceVerified, isFalse);
    });

    test('a snapshot forged by the cloud (not signed by the pinned desktop key) is ignored', () async {
      final session = newSession();
      await session.pair(qrOffer());
      final id = pairBody()['deviceId'] as String;
      final cloud = await PayloadSigner.fromSeed(List<int>.filled(32, 77));
      snapshotItems = [
        await signedDevices(
          [AdminDeviceEntry(deviceId: id, fingerprint: session.deviceFingerprint!, verifiedAt: 1)],
          signer: cloud,
        ),
      ];
      await session.login('owner', 'pw');
      expect(session.deviceVerified, isFalse);
      expect(session.snapshots!.rejected, 1);
    });

    test('a tampered device list is ignored', () async {
      final session = newSession();
      await session.pair(qrOffer());
      final id = pairBody()['deviceId'] as String;
      final item = await signedDevices([AdminDeviceEntry(deviceId: 'someone-else', fingerprint: 'X', verifiedAt: 1)]);
      final payload = Map<String, Object?>.from(item['payload']! as Map)
        ..['devices'] = [
          {'deviceId': id, 'fingerprint': session.deviceFingerprint, 'verifiedAt': 1},
        ];
      snapshotItems = [
        {...item, 'payload': payload},
      ];
      await session.login('owner', 'pw');
      expect(session.deviceVerified, isFalse);
    });

    test('verification is dropped by wipe', () async {
      final session = newSession();
      await session.pair(qrOffer());
      final id = pairBody()['deviceId'] as String;
      snapshotItems = [
        await signedDevices([AdminDeviceEntry(deviceId: id, fingerprint: session.deviceFingerprint!, verifiedAt: 1)]),
      ];
      await session.login('owner', 'pw');
      await session.wipe();
      expect(session.deviceVerified, isFalse);
    });
  });
}
