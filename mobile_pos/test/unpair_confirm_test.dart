// CON-N 349: «إلغاء ربط هذا الجهاز» on the cashier sign-in screen asks first.
// Nothing is cleared before the confirmation; cancelling keeps the pairing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_device/picpos_device.dart';
import 'package:picpos_pos/app.dart';
import 'package:picpos_pos/screens/login_screen.dart';
import 'package:picpos_pos/screens/onboarding_screen.dart';
import 'package:picpos_pos/session/pos_session.dart';
import 'package:picpos_pos/store/pos_holds_store.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'support.dart';

const _fp = 'ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12cd34ef56ab12';

ApiResponse _handle(ApiRequest r) => switch (r.path) {
      '/api/m1/info' => const ApiResponse(200, '{"serverId":"s","apiLevel":1,"tls":true}'),
      '/api/pair' => const ApiResponse(
          200, '{"token":"DEVTOKEN","deviceId":"x","branchId":3,"branchCode":"B3","terminalCode":"B3-T01"}'),
      _ => const ApiResponse(200, '{}'),
    };

Future<PosHoldsStore> _memoryHoldsStore(SecretStore _) async => PosHoldsStore.memory();

void main() {
  setUpAll(loadTestFonts);

  for (final lang in ['ar', 'en']) {
    testWidgets('$lang: unpair asks first, cancel keeps everything, confirm wipes', (tester) async {
      setSurface(tester, kPhone);
      final secrets = MemorySecretStore();
      final transport = FakeTransport(TransportKind.lan, handler: _handle);
      final session = PosSession(secrets, clientFactory: (uri, fp, creds) => DeviceLanClient(
        transport: transport, headers: const ApiHeaderBuilder(appVersion: 't'),
        kind: PosSession.kind, credentials: creds,
      ), holdsStoreFactory: _memoryHoldsStore);
      await tester.runAsync(() => session.pair(PairingPayload(
            version: 2,
            kind: PairingKind.pos,
            url: Uri.parse('https://192.168.1.10:8443'),
            code: 'ABCD2345',
            fingerprint: _fp,
            branchId: 3,
          )));
      await tester.pumpWidget(PicPosPosApp(
        settings: PicPosAppSettings(locale: Locale(lang)),
        session: session,
      ));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      Future<void> openDialog() async {
        await tester.ensureVisible(find.byKey(const Key('login.unpair')));
        await tester.tap(find.byKey(const Key('login.unpair')));
        await tester.pumpAndSettle();
      }

      // 1. The tap opens a dialog and clears nothing.
      await openDialog();
      expect(find.byKey(const Key('unpair.dialog')), findsOneWidget);
      expect(
        find.text(lang == 'ar'
            ? 'سيتوقف هذا الجهاز عن العمل حتى يُقترَن من جديد؛ هل أنت متأكد؟'
            : 'This tablet will stop working until it is paired again. Are you sure?'),
        findsOneWidget,
      );
      expect(find.text(lang == 'ar' ? 'إلغاء' : 'Cancel'), findsOneWidget);
      expect(find.text(lang == 'ar' ? 'إلغاء الربط' : 'Unpair'), findsOneWidget);
      expect(session.paired, isTrue);
      expect(await tester.runAsync(() => secrets.read('pos.deviceToken')), 'DEVTOKEN');

      // 2. Cancel: still paired, still on the sign-in screen, secrets intact.
      await tester.tap(find.byKey(const Key('unpair.cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unpair.dialog')), findsNothing);
      expect(session.paired, isTrue);
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(await tester.runAsync(() => secrets.read('pos.deviceToken')), 'DEVTOKEN');
      expect(await tester.runAsync(() => secrets.read('pos.fingerprint')), _fp);

      // 3. Confirm: the tablet is unpaired and wiped.
      await openDialog();
      await tester.tap(find.byKey(const Key('unpair.confirm')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(session.paired, isFalse);
      expect(transport.requests.where((r) => r.path == '/api/devices/self-revoke'), hasLength(1));
      expect(await tester.runAsync(() => secrets.read('pos.deviceToken')), isNull);
      expect(find.byType(OnboardingScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
