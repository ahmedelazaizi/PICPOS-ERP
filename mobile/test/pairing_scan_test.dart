// Van / Rep QR pairing through an injected scanner (no camera): a good rep QR
// pairs with the cloud; bad / expired / no-TLS / other-app QR and a denied
// camera give a plain message, send nothing, and keep manual entry usable.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_van/data/local_store.dart';
import 'package:picpos_van/screens/common.dart';
import 'package:picpos_van/screens/pairing_screen.dart';
import 'package:picpos_van/state/app_controller.dart';

import 'support/fakes.dart';

final _now = DateTime(2030, 1, 1, 12);

String _qr({
  CloudPairingKind kind = CloudPairingKind.rep,
  String url = 'https://cloud.example',
  Duration life = const Duration(minutes: 5),
  String code = 'ABCDEFGH',
}) =>
    CloudPairingQr.encode(
      kind: kind,
      cloudUrl: url,
      code: code,
      expiresAt: _now.add(life),
      desktopSigningKey: kind == CloudPairingKind.admin ? 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' : null,
    );

void main() {
  late AppController controller;
  late FakeCloudApi api;

  Future<void> open(WidgetTester tester, Future<String?> Function(BuildContext) scanner) async {
    api = FakeCloudApi();
    controller = AppController(store: MemoryLocalStore(), api: api, clock: () => _now);
    await controller.init();
    await tester.pumpWidget(AppScope(
      controller: controller,
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en')],
        home: PairingScreen(scanner: scanner, now: () => _now),
      ),
    ));
  }

  Future<void> scan(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('pair.scan')));
    await tester.pumpAndSettle();
  }

  testWidgets('a good rep QR pairs the device with the cloud', (tester) async {
    await open(tester, (c) async => _qr());
    await scan(tester);
    expect(controller.isPaired, isTrue);
    expect(controller.creds!.baseUrl, 'https://cloud.example');
  });

  final refusals = <String, ({String qr, String message})>{
    'not a pairing QR': (qr: 'hello', message: 'The text is not a valid pairing code.'),
    'an Admin QR': (
      qr: _qr(kind: CloudPairingKind.admin),
      message: 'This code is for another app. Ask the office for a “Rep app” pairing code.'
    ),
    'a LAN (Cashier) QR': (
      qr: '{"v":2,"kind":"pos","url":"https://10.0.0.2:8443","code":"ABCD2345","fp":"${'ab' * 32}"}',
      message: 'This code is for another app. Ask the office for a “Rep app” pairing code.'
    ),
    'an expired QR': (qr: _qr(life: const Duration(minutes: -1)), message: 'Pairing code expired, ask for a new one'),
    'a cloud address without TLS': (
      qr: _qr(url: 'http://cloud.example'),
      message: 'The server address in the code is not encrypted (https); pairing refused.'
    ),
  };
  for (final e in refusals.entries) {
    testWidgets('refuses ${e.key} and stays unpaired', (tester) async {
      await open(tester, (c) async => e.value.qr);
      await scan(tester);
      expect(controller.isPaired, isFalse);
      expect(find.text(e.value.message), findsOneWidget);
    });
  }

  testWidgets('camera denied explains it and leaves manual entry usable', (tester) async {
    await open(tester, (c) async => throw const CameraUnavailableException(permissionDenied: true));
    await scan(tester);
    expect(controller.isPaired, isFalse);
    expect(find.textContaining('Camera permission was denied'), findsOneWidget);
    expect(find.byKey(const Key('pair.url')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pairingCode')), 'ABCDEFGH');
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    expect(controller.isPaired, isTrue, reason: 'the typed address + code still pairs');
  });

  testWidgets('no camera at all shows the unavailable message', (tester) async {
    await open(tester, (c) async => throw const CameraUnavailableException());
    await scan(tester);
    expect(find.textContaining('camera is not available'), findsOneWidget);
  });

  testWidgets('a whole QR pasted in the address field is parsed (and refused when for another app)', (tester) async {
    await open(tester, (c) async => null);
    await tester.enterText(find.byKey(const Key('pair.url')), _qr(kind: CloudPairingKind.admin));
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    expect(controller.isPaired, isFalse);
    expect(find.byKey(const Key('pair.error')), findsOneWidget);
  });
}
