// Admin QR pairing through an injected scanner (no camera): a good QR pairs
// and pins the desktop signing key; bad / expired / no-TLS / other-app QR and
// a denied camera give a plain message and keep manual entry usable.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_admin/admin_session.dart';
import 'package:picpos_admin/screens/onboarding_screen.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

final _now = DateTime(2030, 1, 1, 12);
final _key = base64.encode(List<int>.filled(32, 7));

String _qr({
  String kind = 'admin',
  String url = 'https://cloud.example',
  Duration life = const Duration(minutes: 5),
  String code = 'ABCDEFGH',
}) =>
    CloudPairingQr.encode(
      kind: CloudPairingKind.values.firstWhere((k) => k.name == kind, orElse: () => CloudPairingKind.admin),
      cloudUrl: url,
      code: code,
      expiresAt: _now.add(life),
      desktopSigningKey: kind == 'admin' ? _key : null,
    );

void main() {
  setUpAll(loadTestFonts);

  late MemorySecretStore secrets;
  late FakeTransport transport;

  Future<AdminSession> open(WidgetTester tester, Future<String?> Function(BuildContext, {bool qr}) scanner) async {
    setSurface(tester, kPhone);
    secrets = MemorySecretStore();
    transport = FakeTransport(
      TransportKind.cloud,
      handler: (request) => request.path == '/manage/pair'
          ? ApiResponse(
              200,
              jsonEncode({
                'deviceToken': 'device-secret',
                'deviceId': (request.body as Map)['deviceId'],
                'desktopSigningKey': _key,
                'company': {'name': 'Shop', 'currency': 'JOD', 'decimals': 3},
              }),
            )
          : const ApiResponse(404, '{"error":"not_found"}'),
    );
    final session = AdminSession(
      secrets,
      clientFactory: (url, credentials) => CloudManageClient(
        transport: transport,
        headers: const ApiHeaderBuilder(appVersion: '0.1.0'),
        credentials: credentials,
      ),
    );
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 't',
      home: OnboardingScreen(session: session, onPreview: () {}, scanner: scanner, now: () => _now),
    ));
    return session;
  }

  Future<void> scan(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('admin.scan')));
    await tester.pumpAndSettle();
  }

  testWidgets('a good Admin QR pairs with the cloud and pins the desktop key', (tester) async {
    final session = await open(tester, (c, {bool qr = true}) async => _qr());
    await scan(tester);
    expect(session.paired, isTrue);
    expect(secrets.values['admin.deviceToken'], 'device-secret');
    expect(transport.requests.where((r) => r.path == '/manage/pair'), hasLength(1));
    expect(find.byKey(const Key('admin.keyConfirm')), findsNothing, reason: 'the QR already pins the key');
  });

  final refusals = <String, ({String qr, String message})>{
    'not a pairing QR': (qr: 'hello', message: 'The text is not a valid pairing code.'),
    'a Van / Rep QR': (qr: _qr(kind: 'rep'), message: 'This code is for another app. Ask the office for an “Admin app” pairing code.'),
    'a LAN (Cashier) QR': (
      qr: '{"v":2,"kind":"pos","url":"https://10.0.0.2:8443","code":"ABCD2345","fp":"${'ab' * 32}"}',
      message: 'This code is for another app. Ask the office for an “Admin app” pairing code.'
    ),
    'an expired QR': (qr: _qr(life: const Duration(minutes: -1)), message: 'Pairing code expired'),
    'a cloud address without TLS': (
      qr: _qr(url: 'http://cloud.example'),
      message: 'The server address in the code is not encrypted (https); pairing refused.'
    ),
  };
  for (final e in refusals.entries) {
    testWidgets('refuses ${e.key} and sends nothing', (tester) async {
      final session = await open(tester, (c, {bool qr = true}) async => e.value.qr);
      await scan(tester);
      expect(session.paired, isFalse);
      expect(transport.requests, isEmpty);
      expect(find.textContaining(e.value.message), findsOneWidget);
    });
  }

  testWidgets('camera denied explains it and leaves manual entry usable', (tester) async {
    final session = await open(
        tester, (c, {bool qr = true}) async => throw const CameraUnavailableException(permissionDenied: true));
    await scan(tester);
    expect(session.paired, isFalse);
    expect(find.textContaining('Camera permission was denied'), findsOneWidget);
    for (final k in ['admin.url', 'admin.code', 'admin.offer', 'admin.pair']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
  });

  testWidgets('no camera at all shows the unavailable message', (tester) async {
    await open(tester, (c, {bool qr = true}) async => throw const CameraUnavailableException());
    await scan(tester);
    expect(find.textContaining('camera is not available'), findsOneWidget);
  });
}
