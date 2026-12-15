// CON-D D12: the office shows ONE connection code (hidden until asked, copy
// in one tap, derived from the same offer, no extra secret on screen) and the
// certificate fingerprint has a copy button.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show ConnectionCode;
import 'package:picpos_erp/presentation/widgets/settings/connection_code_panel.dart';
import 'package:picpos_erp/presentation/widgets/settings/lan_pairing_dialog.dart';
import 'package:picpos_erp/presentation/widgets/settings/lan_transport_section.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';

const _fp = 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12';

void main() {
  late DateTime now;
  late LanPairingService service;
  final clipboard = <String>[];

  setUp(() {
    now = DateTime.now();
    service = LanPairingService.forTesting(
      installSecret: 'per-install-secret-with-at-least-32-bytes',
      now: () => now,
      makeCode: () => '5QZEC2GU',
    );
    clipboard.clear();
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') clipboard.add((call.arguments as Map)['text'] as String);
        return null;
      },
    );
  });

  tearDown(() {
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Future<PairingOffer> issue({String host = '192.168.1.3'}) =>
      service.issuePairingCode(actorUserId: 1, serverHost: host, port: 8080, serverFingerprint: _fp);

  Widget host(Widget child) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child)));

  /// Every string a widget on screen renders (Text, SelectableText).
  List<String> allTexts(WidgetTester tester) => [
        for (final w in tester.widgetList<Text>(find.byType(Text))) w.data ?? w.textSpan?.toPlainText() ?? '',
        for (final w in tester.widgetList<SelectableText>(find.byType(SelectableText))) w.data ?? '',
      ];

  testWidgets('the code is hidden until asked, then shown with a copy button', (tester) async {
    final offer = await issue();
    final expected = ConnectionCode.forOffer(pairingCode: '5QZEC2GU', fingerprintHex: _fp, host: '192.168.1.3', port: 8080).encode();
    await tester.pumpWidget(host(ConnectionCodePanel(offer: offer, now: () => now)));
    expect(find.byKey(const Key('connection_code.text')), findsNothing);
    expect(find.byKey(const Key('connection_code.show')), findsOneWidget);
    expect(allTexts(tester).any((t) => t.contains(expected)), isFalse);
    expect(allTexts(tester).any((t) => t.contains(_fp.substring(0, 20))), isFalse);

    await tester.tap(find.byKey(const Key('connection_code.show')));
    await tester.pump();
    expect(find.byKey(const Key('connection_code.text')), findsOneWidget);
    expect(tester.widget<SelectableText>(find.byKey(const Key('connection_code.text'))).data, expected);
    expect(tester.widget<SelectableText>(find.byKey(const Key('connection_code.text'))).textDirection, TextDirection.ltr);

    await tester.tap(find.byKey(const Key('connection_code.hide')));
    await tester.pump();
    expect(find.byKey(const Key('connection_code.text')), findsNothing);
  });

  testWidgets('copy puts exactly the connection code on the clipboard', (tester) async {
    final offer = await issue();
    final expected = ConnectionCode.forOffer(pairingCode: '5QZEC2GU', fingerprintHex: _fp, host: '192.168.1.3', port: 8080).encode();
    await tester.pumpWidget(host(ConnectionCodePanel(offer: offer, now: () => now)));
    await tester.tap(find.byKey(const Key('connection_code.show')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('connection_code.copy')));
    await tester.pump();
    expect(clipboard, [expected]);
    await tester.pump(const Duration(seconds: 5)); // let the toast go
  });

  testWidgets('the code decodes to this offer, and the phone-side values pair on the real service', (tester) async {
    final offer = await issue();
    final decoded = ConnectionCode.decode(ConnectionCodePanel.codeOf(offer).code!);
    expect(decoded.pairingCode, offer.code);
    expect(decoded.host, '192.168.1.3');
    expect(decoded.port, 8080);
    expect(decoded.matchesFingerprint(_fp), isTrue);
    // D13: the unchanged service accepts the code the phone extracted, once.
    final first = await service.pair(LanPairingRequest(
        code: decoded.pairingCode, deviceId: 'phone-1', deviceName: 'Cashier', ip: '10.0.0.5'));
    expect(first.status, LanPairingStatus.success);
    final again = await service.pair(LanPairingRequest(
        code: decoded.pairingCode, deviceId: 'phone-2', deviceName: 'Other', ip: '10.0.0.6'));
    expect(again.status, LanPairingStatus.invalidCode, reason: 'one time only');
  });

  testWidgets('nothing secret is rendered besides the code itself', (tester) async {
    final offer = await issue();
    await tester.pumpWidget(host(ConnectionCodePanel(offer: offer, service: service, now: () => now)));
    await tester.tap(find.byKey(const Key('connection_code.show')));
    await tester.pump();
    final shown = ConnectionCodePanel.codeOf(offer).code!;
    for (final t in allTexts(tester)) {
      if (t == shown) continue;
      expect(t.contains(_fp.substring(0, 20)), isFalse, reason: t);
      expect(t.contains('serverFingerprint'), isFalse, reason: t);
      expect(t.contains('pairingCode'), isFalse, reason: t);
      expect(t.contains(offer.code), isFalse, reason: t);
    }
  });

  testWidgets('a host name (not IPv4) says so and offers no code', (tester) async {
    final offer = await issue(host: 'office.local');
    await tester.pumpWidget(host(ConnectionCodePanel(offer: offer, now: () => now)));
    expect(find.byKey(const Key('connection_code.show')), findsNothing);
    expect(find.byKey(const Key('connection_code.unavailable')), findsOneWidget);
  });

  testWidgets('an offer without address data shows nothing at all', (tester) async {
    final offer = PairingOffer(code: 'ABCD2345', expiresAt: now.add(const Duration(minutes: 10)), qrPayload: '{"pairingCode":"ABCD2345"}');
    await tester.pumpWidget(host(ConnectionCodePanel(offer: offer, now: () => now)));
    expect(find.byKey(const Key('connection_code.show')), findsNothing);
    expect(find.byKey(const Key('connection_code.unavailable')), findsNothing);
  });

  testWidgets('expiry hides the code and asks for a new one', (tester) async {
    final offer = await issue();
    await tester.pumpWidget(host(ConnectionCodePanel(offer: offer, service: service, now: () => now, pollInterval: const Duration(seconds: 1))));
    await tester.tap(find.byKey(const Key('connection_code.show')));
    await tester.pump();
    expect(find.byKey(const Key('connection_code.text')), findsOneWidget);
    now = now.add(const Duration(minutes: 11));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byKey(const Key('connection_code.text')), findsNothing);
    expect(find.byKey(const Key('connection_code.expired')), findsOneWidget);
    expect(find.text('أصدر رمزاً جديداً'), findsOneWidget);
  });

  testWidgets('a successful pairing turns the panel into "linked" and removes the spent code', (tester) async {
    final offer = await issue();
    await tester.pumpWidget(host(ConnectionCodePanel(offer: offer, service: service, now: () => now, pollInterval: const Duration(seconds: 1))));
    await tester.tap(find.byKey(const Key('connection_code.show')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('connection_code.linked')), findsNothing);
    await tester.runAsync(() => service.pair(LanPairingRequest(
        code: offer.code, deviceId: 'phone-1', deviceName: 'Cashier phone', ip: '10.0.0.5')));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byKey(const Key('connection_code.linked')), findsOneWidget);
    expect(find.textContaining('Cashier phone'), findsOneWidget);
    expect(find.byKey(const Key('connection_code.text')), findsNothing);
  });

  testWidgets('the dialog keeps "copy QR data" and gains the connection code panel', (tester) async {
    final offer = await issue();
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LanPairingDialog(offer: offer))));
    await tester.pump();
    expect(find.text('نسخ بيانات QR'), findsOneWidget);
    expect(find.byKey(const Key('connection_code.show')), findsOneWidget);
    expect(find.byKey(const Key('connection_code.text')), findsNothing);
    final qr = jsonDecode(offer.qrPayload) as Map;
    expect(qr['pairingCode'], offer.code, reason: 'the QR payload is unchanged');
  });

  testWidgets('the certificate fingerprint has a copy button', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: LanTransportSection(loadFingerprint: () async => _fp)))));
    await tester.pump();
    await tester.pump();
    expect(find.text(_fp), findsOneWidget);
    await tester.tap(find.byKey(const Key('lan_transport.copy_fingerprint')));
    await tester.pump();
    expect(clipboard, [_fp]);
    await tester.pump(const Duration(seconds: 5));
  });
}