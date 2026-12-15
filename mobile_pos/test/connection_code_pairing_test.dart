// Cashier pairing with the single "connection code" (CON-D, plan D11):
// paste -> decode -> the office proves its certificate -> the ordinary pairing
// path. The host is a fake transport; no certificate is generated here (the
// real TLS handshake is covered in packages/picpos_api_client).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/l10n/strings.dart';
import 'package:picpos_pos/screens/onboarding_screen.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _fp = 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12';

class _Host {
  final List<ApiRequest> requests = [];
  final List<String> fingerprints = [];

  PosClientFactory get factory => (uri, fp, creds) {
        fingerprints.add(fp);
        final t = FakeTransport(TransportKind.lan, baseUri: uri, handler: (r) {
          requests.add(r);
          return switch (r.path) {
            '/api/m1/info' => const ApiResponse(200, '{"serverId":"s","apiLevel":1,"tls":true}'),
            '/api/pair' => const ApiResponse(200, '{"token":"DEVTOKEN","deviceId":"x","branchId":3,"branchCode":"B3","terminalCode":"B3-T01"}'),
            _ => const ApiResponse(200, '{}'),
          };
        });
        return DeviceLanClient(
            transport: t, headers: const ApiHeaderBuilder(appVersion: 't'), kind: PosSession.kind, credentials: creds);
      };
}

String _code({String pairing = '5QZEC2GU'}) =>
    ConnectionCode.forOffer(pairingCode: pairing, fingerprintHex: _fp, host: '192.168.1.3', port: 8080).encode();

void main() {
  setUpAll(loadTestFonts);

  late _Host host;
  late MemorySecretStore secrets;
  late PosSession session;
  late List<(String, int, String)> probes;

  Future<void> open(WidgetTester tester, {FingerprintProbe? probe}) async {
    setSurface(tester, kPhone);
    host = _Host();
    secrets = MemorySecretStore();
    session = PosSession(secrets, clientFactory: host.factory);
    probes = [];
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(),
      title: (l) => 'PicPos',
      home: OnboardingScreen(
        session: session,
        connectionProbe: probe ??
            (h, p, prefix) async {
              probes.add((h, p, prefix));
              return _fp;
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

  String ar(String key) => S.table.lookup(key, ar: true);

  testWidgets('a pasted valid code pairs through the ordinary path with the FULL pin', (tester) async {
    await open(tester);
    await submit(tester, _code());
    expect(tester.takeException(), isNull);
    expect(session.paired, isTrue);
    expect(probes, [('192.168.1.3', 8080, _fp.substring(0, 20))]);
    expect(host.fingerprints, everyElement(_fp), reason: 'the client is pinned to the full 64-hex fingerprint');
    final pair = host.requests.firstWhere((r) => r.path == '/api/pair');
    expect(pair.body, containsPair('pairingCode', '5QZEC2GU'));
    expect(pair.body, containsPair('deviceKind', 'pos'));
    expect(await secrets.read('pos.url'), 'https://192.168.1.3:8080');
    expect(await secrets.read('pos.fingerprint'), _fp);
    expect(await secrets.read('pos.deviceToken'), 'DEVTOKEN');
  });

  testWidgets('lower case, spaces and missing dashes are accepted and the field regroups', (tester) async {
    await open(tester);
    final messy = _code().toLowerCase().replaceAll('-', ' ');
    await tester.enterText(find.byKey(const Key('onboarding.connectionCode')), messy);
    await tester.pump();
    final shown = tester.widget<TextField>(find.byKey(const Key('onboarding.connectionCode'))).controller!.text;
    expect(shown, _code());
    await tester.ensureVisible(find.byKey(const Key('onboarding.connect')));
    await tester.tap(find.byKey(const Key('onboarding.connect')));
    await tester.pumpAndSettle();
    expect(session.paired, isTrue);
  });

  testWidgets('the field is always left-to-right, in an Arabic app too', (tester) async {
    await open(tester);
    final f = tester.widget<TextField>(find.byKey(const Key('onboarding.connectionCode')));
    expect(f.textDirection, TextDirection.ltr);
    expect(f.autocorrect, isFalse);
    expect(f.enableSuggestions, isFalse);
  });

  testWidgets('a damaged code shows a polite Arabic message, never connects, shows no raw text', (tester) async {
    await open(tester);
    final good = _code();
    final bad = '${good.substring(0, 6)}${good[6] == 'A' ? 'B' : 'A'}${good.substring(7)}';
    await submit(tester, bad);
    expect(find.text(ar('err_bad_checksum')), findsOneWidget);
    expect(ar('err_bad_checksum'), contains('رمز الاتصال غير صحيح'));
    expect(probes, isEmpty, reason: 'no network is touched for a mistyped code');
    expect(host.requests, isEmpty);
    expect(session.paired, isFalse);
    final shown = tester.widget<Text>(find.byKey(const Key('onboarding.error'))).data!;
    for (final raw in ['bad_checksum', 'ConnectionCodeException', 'Exception', bad, '5QZE']) {
      expect(shown.contains(raw), isFalse, reason: raw);
    }
  });

  testWidgets('wrong length, a foreign symbol and an empty field are refused politely', (tester) async {
    await open(tester);
    for (final (text, key) in [
      ('', 'err_bad_length'),
      ('ABCD-EFGH', 'err_bad_length'),
      ('${_code().substring(0, 43)}0', 'err_bad_char'),
    ]) {
      await submit(tester, text);
      expect(find.text(ar(key)), findsOneWidget, reason: text);
    }
    expect(host.requests, isEmpty);
    expect(session.paired, isFalse);
  });

  testWidgets('an office whose certificate does not match the code is refused before anything is sent', (tester) async {
    await open(tester, probe: (h, p, prefix) async => 'ff${_fp.substring(2)}');
    await submit(tester, _code());
    expect(find.text(ar('err_cert_mismatch')), findsOneWidget);
    expect(host.requests, isEmpty, reason: 'the one-time code is not sent to an unverified host');
    expect(session.paired, isFalse);
    expect(await secrets.read('pos.deviceToken'), isNull);
  });

  testWidgets('an unreachable office shows a plain message', (tester) async {
    await open(tester, probe: (h, p, prefix) async => throw const SocketException('x'));
    await submit(tester, _code());
    expect(find.text(ar('err_unreachable')), findsOneWidget);
    expect(session.paired, isFalse);
  });

  testWidgets('a used or wrong pairing code is the honest invalid-code message', (tester) async {
    setSurface(tester, kPhone);
    secrets = MemorySecretStore();
    session = PosSession(secrets, clientFactory: (uri, fp, creds) {
      final t = FakeTransport(TransportKind.lan, baseUri: uri, handler: (r) => switch (r.path) {
            '/api/m1/info' => const ApiResponse(200, '{"serverId":"s","apiLevel":1,"tls":true}'),
            _ => const ApiResponse(401, '{"error":"bad"}'),
          });
      return DeviceLanClient(
          transport: t, headers: const ApiHeaderBuilder(appVersion: 't'), kind: PosSession.kind, credentials: creds);
    });
    await tester.pumpWidget(PicPosMaterialApp(
      settings: PicPosAppSettings(),
      title: (l) => 'PicPos',
      home: OnboardingScreen(session: session, connectionProbe: (h, p, prefix) async => _fp),
    ));
    await tester.pumpAndSettle();
    await submit(tester, _code());
    expect(find.text(ar('err_invalid_code')), findsOneWidget);
    expect(session.paired, isFalse);
  });

  testWidgets('the three old fields still work under advanced options', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('onboarding.address')), findsNothing, reason: 'collapsed by default');
    await tester.ensureVisible(find.byKey(const Key('onboarding.advanced')));
    await tester.tap(find.byKey(const Key('onboarding.advanced')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('onboarding.address')), '192.168.1.3:8080');
    await tester.enterText(find.byKey(const Key('onboarding.code')), 'abcd2345');
    await tester.enterText(find.byKey(const Key('onboarding.fingerprint')), _fp);
    await tester.ensureVisible(find.byKey(const Key('onboarding.pair')));
    await tester.tap(find.byKey(const Key('onboarding.pair')));
    await tester.pumpAndSettle();
    expect(session.paired, isTrue);
    expect(probes, isEmpty, reason: 'the old path does not use the probe');
    expect(host.requests.firstWhere((r) => r.path == '/api/pair').body, containsPair('pairingCode', 'ABCD2345'));
  });

  testWidgets('every connection-code error has an Arabic and an English message', (tester) async {
    for (final k in ['bad_length', 'bad_char', 'bad_checksum', 'bad_address', 'unsupported_version', 'cert_mismatch', 'unreachable']) {
      expect(S.hasError(k), isTrue, reason: k);
      expect(S.table.lookup('err_$k', ar: false), isNotEmpty);
    }
  });
}