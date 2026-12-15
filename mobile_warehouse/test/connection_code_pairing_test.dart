// Warehouse pairing with the single "connection code" (CON-D, plan D11):
// paste -> decode -> the office proves its certificate -> the ordinary pairing
// path. The office is a fake transport; the real TLS handshake is covered in
// packages/picpos_api_client.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/l10n/strings.dart';
import 'package:picpos_warehouse/screens/onboarding_page.dart';
import 'package:picpos_warehouse/session/wh_session.dart';

import 'fakes.dart';
import 'support.dart';

String _code({String pairing = 'PAQR2345'}) =>
    ConnectionCode.forOffer(pairingCode: pairing, fingerprintHex: kFingerprint, host: '192.168.1.5', port: 8443).encode();

void main() {
  late FakeDesktop desktop;
  late MemorySecretStore secrets;
  late WhSession session;
  late List<String> prefixes;

  Future<void> open(WidgetTester tester, {FingerprintProbe? probe, Locale locale = const Locale('en')}) async {
    setSurface(tester, kPhone);
    desktop = FakeDesktop();
    secrets = MemorySecretStore();
    session = desktop.session(secrets);
    await session.restore();
    prefixes = [];
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(locale: locale),
      title: (_) => 't',
      home: OnboardingPage(
        session: session,
        connectionProbe: probe ??
            (h, p, prefix) async {
              prefixes.add(prefix);
              return kFingerprint;
            },
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String text) async {
    await tester.enterText(find.byKey(const Key('onboarding.connectionCode')), text);
    await tester.ensureVisible(find.byKey(const Key('onboarding.connect')));
    await tester.tap(find.byKey(const Key('onboarding.connect')));
    await tester.pumpAndSettle();
  }

  String en(String key) => S.table.lookup(key, ar: false);

  testWidgets('a pasted valid code pairs through the ordinary path with the FULL pin', (tester) async {
    await open(tester);
    await submit(tester, _code());
    expect(tester.takeException(), isNull);
    expect(session.paired, isTrue);
    expect(prefixes, [kFingerprint.substring(0, 20)]);
    expect(desktop.lastFingerprint, kFingerprint, reason: 'pinned to the full 64-hex fingerprint');
    expect(desktop.lastBase, Uri.parse('https://192.168.1.5:8443'));
    expect(await secrets.read('wh.fingerprint'), kFingerprint);
  });

  testWidgets('lower case, spaces and missing dashes are accepted and the field regroups', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const Key('onboarding.connectionCode')), _code().toLowerCase().replaceAll('-', ' '));
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('onboarding.connectionCode'))).controller!.text, _code());
    expect(tester.widget<TextField>(find.byKey(const Key('onboarding.connectionCode'))).textDirection, TextDirection.ltr);
    await tester.ensureVisible(find.byKey(const Key('onboarding.connect')));
    await tester.tap(find.byKey(const Key('onboarding.connect')));
    await tester.pumpAndSettle();
    expect(session.paired, isTrue);
  });

  testWidgets('a damaged code shows a polite message, never connects, shows no raw text', (tester) async {
    await open(tester);
    final good = _code();
    final bad = '${good.substring(0, 6)}${good[6] == 'A' ? 'B' : 'A'}${good.substring(7)}';
    await submit(tester, bad);
    expect(find.text(en('err_bad_checksum')), findsOneWidget);
    expect(prefixes, isEmpty);
    expect(desktop.transports, isEmpty, reason: 'no client is even built for a mistyped code');
    expect(session.paired, isFalse);
    final shown = tester.widget<Text>(find.byKey(const Key('onboarding.error'))).data!;
    for (final raw in ['bad_checksum', 'ConnectionCodeException', 'Exception', bad, 'PAQR']) {
      expect(shown.contains(raw), isFalse, reason: raw);
    }
  });

  testWidgets('the Arabic message is the plain one from the design', (tester) async {
    await open(tester, locale: const Locale('ar'));
    await submit(tester, 'ABCD');
    expect(find.text('رمز الاتصال غير صحيح، أعد كتابته أو امسح QR.'), findsOneWidget);
  });

  testWidgets('an office whose certificate does not match the code is refused before anything is sent', (tester) async {
    await open(tester, probe: (h, p, prefix) async => 'ff${kFingerprint.substring(2)}');
    await submit(tester, _code());
    expect(find.text(en('err_cert_mismatch')), findsOneWidget);
    expect(desktop.transports, isEmpty);
    expect(session.paired, isFalse);
  });

  testWidgets('an unreachable office shows a plain message', (tester) async {
    await open(tester, probe: (h, p, prefix) async => throw const SocketException('x'));
    await submit(tester, _code());
    expect(find.text(en('err_unreachable')), findsOneWidget);
    expect(session.paired, isFalse);
  });

  testWidgets('a used or wrong pairing code shows the existing refusal', (tester) async {
    await open(tester);
    desktop.codeValid = false;
    await submit(tester, _code());
    expect(session.paired, isFalse);
    expect(find.byKey(const Key('onboarding.error')), findsOneWidget);
  });

  testWidgets('the three old fields still work under advanced options', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('onboarding.address')), findsNothing, reason: 'collapsed by default');
    await tester.ensureVisible(find.byKey(const Key('onboarding.advanced')));
    await tester.tap(find.byKey(const Key('onboarding.advanced')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('onboarding.address')), '192.168.1.5:8443');
    await tester.enterText(find.byKey(const Key('onboarding.code')), 'pair1234');
    await tester.enterText(find.byKey(const Key('onboarding.fingerprint')), kFingerprint);
    await tester.ensureVisible(find.byKey(const Key('onboarding.pair')));
    await tester.tap(find.byKey(const Key('onboarding.pair')));
    await tester.pumpAndSettle();
    expect(session.paired, isTrue);
    expect(prefixes, isEmpty);
  });

  testWidgets('every connection-code error has an Arabic and an English message', (tester) async {
    for (final k in ['bad_length', 'bad_char', 'bad_checksum', 'bad_address', 'unsupported_version', 'cert_mismatch', 'unreachable']) {
      expect(S.table.entries.containsKey('err_$k'), isTrue, reason: k);
      expect(S.table.lookup('err_$k', ar: true), isNotEmpty);
    }
  });
}