// Cashier QR pairing refusals through an injected scanner (no camera): bad QR,
// another app's QR, expired payload, no TLS, camera denied -> manual entry.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/l10n/strings.dart';
import 'package:picpos_pos/screens/onboarding_screen.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _fp = 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12';

String _qr({String kind = 'pos', String url = 'https://192.168.1.10:8443', Duration life = const Duration(minutes: 5)}) =>
    '{"v":2,"kind":"$kind","url":"$url","code":"ABCD2345",'
    '"exp":${DateTime.now().add(life).millisecondsSinceEpoch},"fp":"$_fp","branchId":3}';

void main() {
  Future<PosSession> open(WidgetTester tester, Future<String?> Function(BuildContext, {bool qr}) scanner) async {
    setSurface(tester, kPhone);
    final session = PosSession(MemorySecretStore());
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(),
      title: (l) => 'PicPos',
      home: OnboardingScreen(session: session, scanner: scanner),
    ));
    return session;
  }

  Future<void> scan(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('onboarding.scan')));
    await tester.pumpAndSettle();
  }

  final refusals = <String, ({String qr, String error})>{
    'not a pairing QR': (qr: 'hello', error: 'err_not_json'),
    'a warehouse QR': (qr: _qr(kind: 'warehouse'), error: 'err_wrong_kind'),
    'an Admin / Van cloud QR': (
      qr: '{"v":1,"kind":"rep","cloudUrl":"https://c.example","cloudCode":"ABCDEFGH"}',
      error: 'err_wrong_kind'
    ),
    'an expired payload': (qr: _qr(life: const Duration(minutes: -1)), error: 'err_expired'),
    'a host without TLS': (qr: _qr(url: 'http://192.168.1.10:8080'), error: 'err_not_https'),
  };
  for (final e in refusals.entries) {
    testWidgets('refuses ${e.key} with a plain message and stays unpaired', (tester) async {
      final session = await open(tester, (c, {bool qr = true}) async => e.value.qr);
      await scan(tester);
      expect(session.paired, isFalse);
      expect(find.byKey(const Key('onboarding.error')), findsOneWidget);
      expect(find.text(S.table.lookup(e.value.error, ar: true)), findsOneWidget);
    });
  }

  testWidgets('camera denied explains it and leaves manual entry usable', (tester) async {
    final session = await open(tester, (c, {bool qr = true}) async => throw const CameraUnavailableException(permissionDenied: true));
    await scan(tester);
    expect(session.paired, isFalse);
    expect(find.text(S.table.lookup('err_camera_denied', ar: true)), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('onboarding.advanced')));
    await tester.tap(find.byKey(const Key('onboarding.advanced')));
    await tester.pumpAndSettle();
    for (final k in ['onboarding.address', 'onboarding.code', 'onboarding.fingerprint', 'onboarding.pair']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    await tester.enterText(find.byKey(const Key('onboarding.address')), '192.168.1.10');
    expect(find.text('192.168.1.10'), findsOneWidget);
  });

  testWidgets('no camera at all shows the unavailable message', (tester) async {
    await open(tester, (c, {bool qr = true}) async => throw const CameraUnavailableException());
    await scan(tester);
    expect(find.text(S.table.lookup('err_camera_unavailable', ar: true)), findsOneWidget);
  });
}
