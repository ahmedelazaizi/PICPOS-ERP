// Defect 364: a consumed LAN offer must disappear from the entire dialog.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/widgets/settings/lan_pairing_dialog.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';

void main() {
  testWidgets('pairing replaces the entire dialog and hides its offer', (tester) async {
    final service = LanPairingService.forTesting(
      installSecret: 'per-install-secret-with-at-least-32-bytes',
      makeCode: () => '5QZEC2GU',
    );
    final offer = await service.issuePairingCode(
      actorUserId: 1, serverHost: '192.168.1.3', port: 8080,
      serverFingerprint: 'ab' * 32,
    );
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: LanPairingDialog(offer: offer, service: service),
    )));
    await tester.pump();
    expect(find.byKey(const Key('lan_pairing_qr')), findsOneWidget);
    expect(find.byKey(const Key('connection_code.text')), findsNothing);
    await tester.runAsync(() => service.pair(LanPairingRequest(
      code: offer.code, deviceId: 'phone-1', deviceName: 'Cashier', ip: '10.0.0.5',
    )));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('تم الربط'), findsOneWidget);
    expect(find.byKey(const Key('lan_pairing_qr')), findsNothing);
    expect(find.text(offer.code), findsNothing);
    expect(find.byKey(const Key('connection_code.text')), findsNothing);
  });

  testWidgets('an expired offer can be replaced', (tester) async {
    final expired = PairingOffer(code: 'ABCD2345',
      expiresAt: DateTime.now().subtract(const Duration(seconds: 1)), qrPayload: '{}');
    final fresh = PairingOffer(code: 'EFGH2345',
      expiresAt: DateTime.now().add(const Duration(minutes: 10)), qrPayload: '{}');
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LanPairingDialog(
      offer: expired, reissue: () async => fresh,
    ))));
    await tester.tap(find.byKey(const Key('connection_code.expired')));
    await tester.pump();
    expect(find.text('EFGH2345'), findsOneWidget);
    expect(find.text('ABCD2345'), findsNothing);
  });

  testWidgets('another offer pairing does not complete this dialog', (tester) async {
    var issued = 0;
    final service = LanPairingService.forTesting(
      installSecret: 'per-install-secret-with-at-least-32-bytes',
      makeCode: () => issued++ == 0 ? '5QZEC2GU' : '7QZEC2GU',
    );
    Future<PairingOffer> issue() => service.issuePairingCode(
      actorUserId: 1, serverHost: '192.168.1.3', port: 8080,
      serverFingerprint: 'ab' * 32,
    );
    final first = await issue();
    await tester.binding.setSurfaceSize(const Size(900, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: LanPairingDialog(offer: first, service: service),
    )));
    await tester.pump();
    final second = await issue();
    await tester.runAsync(() => service.pair(LanPairingRequest(
      code: second.code, deviceId: 'other', deviceName: 'Other', ip: '10.0.0.6',
    )));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('تم الربط'), findsNothing);
    expect(find.byKey(const Key('lan_pairing_qr')), findsOneWidget);
  });
}
