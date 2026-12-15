// Warehouse QR pairing refusals through an injected scanner (no camera):
// expired payload, no TLS, another app's QR, camera denied -> manual entry.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/screens/onboarding_page.dart';
import 'package:picpos_warehouse/session/wh_session.dart';

import 'fakes.dart';
import 'support.dart';

void main() {
  final past = DateTime.now().subtract(const Duration(minutes: 1)).millisecondsSinceEpoch;

  Future<WhSession> open(WidgetTester tester, Future<String?> Function(BuildContext, {bool qr}) scanner) async {
    setSurface(tester, kPhone);
    final s = FakeDesktop().session(MemorySecretStore());
    await s.restore();
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(locale: const Locale('en')),
      title: (_) => 't',
      home: OnboardingPage(session: s, scanner: scanner),
    ));
    return s;
  }

  Future<void> scan(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('onboarding.scan')));
    await tester.pumpAndSettle();
  }

  final desktop = FakeDesktop();
  final refusals = <String, ({String qr, String message})>{
    'an expired payload': (qr: desktop.qr(exp: past), message: 'The code has expired; ask for a new one.'),
    'a payload for the Cashier app': (qr: desktop.qr(kind: 'pos'), message: 'This code is not for the Warehouse app.'),
    'an Admin / Van cloud QR': (
      qr: '{"v":1,"kind":"admin","cloudUrl":"https://c.example","cloudCode":"ABCDEFGH"}',
      message: 'This code is not for the Warehouse app.'
    ),
    'a host without TLS': (
      qr: desktop.qr().replaceFirst('https://', 'http://'),
      message: 'The code has no https address.'
    ),
  };
  for (final e in refusals.entries) {
    testWidgets('refuses ${e.key} and stays unpaired', (tester) async {
      final s = await open(tester, (c, {bool qr = true}) async => e.value.qr);
      await scan(tester);
      expect(s.paired, isFalse);
      expect(find.text(e.value.message), findsOneWidget);
    });
  }

  testWidgets('camera denied explains it and leaves manual entry usable', (tester) async {
    final s = await open(
        tester, (c, {bool qr = true}) async => throw const CameraUnavailableException(permissionDenied: true));
    await scan(tester);
    expect(s.paired, isFalse);
    expect(find.textContaining('Camera permission was denied'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('onboarding.advanced')));
    await tester.tap(find.byKey(const Key('onboarding.advanced')));
    await tester.pumpAndSettle();
    for (final k in ['onboarding.address', 'onboarding.code', 'onboarding.fingerprint', 'onboarding.pair']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
  });

  testWidgets('no camera at all shows the unavailable message', (tester) async {
    await open(tester, (c, {bool qr = true}) async => throw const CameraUnavailableException());
    await scan(tester);
    expect(find.textContaining('camera is not available'), findsOneWidget);
  });
}
