import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/presentation/hr_picpos/widgets/rep_pairing_flow.dart';
import 'package:picpos_erp/presentation/widgets/settings/lan_pairing_dialog.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart' as lan;
import 'package:picpos_erp/presentation/widgets/settings/pairing_qr_image.dart';

final _fp = 'cd' * 32;

/// Each app kind gets its own QR: the desktop dialog renders the payload the
/// service issued for that kind, and the phone-side parser accepts exactly it.
void main() {
  late lan.LanPairingService service;
  setUp(() => service = lan.LanPairingService.forTesting(installSecret: 's' * 43));

  Future<String> shownQr(WidgetTester tester, lan.PairingOffer offer) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LanPairingDialog(offer: offer))));
    return tester.widget<PairingQrImage>(find.byKey(const Key('lan_pairing_qr'))).data;
  }

  testWidgets('Cashier («pos» + branch): the dialog QR is a pos payload with the branch', (tester) async {
    final offer = await service.issuePairingCode(
        serverHost: '10.0.0.2', port: 8443, serverFingerprint: _fp, actorUserId: 1, deviceKind: 'pos', branchId: 4);
    final qr = await shownQr(tester, offer);
    final p = PairingPayload.parse(qr);
    expect(p.kind, PairingKind.pos);
    expect(p.branchId, 4);
    expect(p.fingerprint, _fp);
    expect(p.code, offer.code);
    expect(find.text(offer.code), findsOneWidget);
  });

  testWidgets('Warehouse («warehouse» + branch): the dialog QR is a warehouse payload', (tester) async {
    final offer = await service.issuePairingCode(
        serverHost: '10.0.0.2', port: 8443, serverFingerprint: _fp, actorUserId: 1, deviceKind: 'warehouse', branchId: 2);
    final p = PairingPayload.parse(await shownQr(tester, offer));
    expect(p.kind, PairingKind.warehouse);
    expect(p.branchId, 2);
    expect(p.url, Uri.parse('https://10.0.0.2:8443'));
  });

  testWidgets('Admin on the LAN («admin»): the dialog QR is an admin payload', (tester) async {
    final offer = await service.issuePairingCode(
        serverHost: '10.0.0.2', port: 8443, serverFingerprint: _fp, actorUserId: 1, deviceKind: 'admin');
    final p = PairingPayload.parse(await shownQr(tester, offer));
    expect(p.kind, PairingKind.admin);
  });

  testWidgets('the QR of one kind is refused by the other app', (tester) async {
    final offer = await service.issuePairingCode(
        serverHost: '10.0.0.2', port: 8443, serverFingerprint: _fp, actorUserId: 1, deviceKind: 'pos', branchId: 1);
    final p = PairingPayload.parse(await shownQr(tester, offer));
    expect(() => p.requireFor(PairingKind.warehouse, DateTime.now()), throwsFormatException);
  });

  testWidgets('Van / Rep: the card shows a rep QR with the cloud address and expiry', (tester) async {
    final exp = DateTime.now().add(const Duration(minutes: 10));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RepPairingQrCard(issued: {
          'code': 'ABCDEFGH',
          'cloudUrl': 'https://cloud.example',
          'expiresAt': exp.millisecondsSinceEpoch,
        }),
      ),
    ));
    final data = tester.widget<PairingQrImage>(find.byKey(const Key('ef_rep_pairing_qr'))).data;
    final q = CloudPairingQr.parse(data, expected: CloudPairingKind.rep, now: DateTime.now());
    expect(q.code, 'ABCDEFGH');
    expect(q.cloudUrl, Uri.parse('https://cloud.example'));
    expect(q.expiresAt!.millisecondsSinceEpoch, exp.millisecondsSinceEpoch);
    expect(jsonDecode(data)['kind'], 'rep');
    expect(() => CloudPairingQr.parse(data, expected: CloudPairingKind.admin, now: DateTime.now()), throwsFormatException);
  });

  testWidgets('Van / Rep: no cloud address, no QR (the typed code still shows elsewhere)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: RepPairingQrCard(issued: {'code': 'ABCDEFGH'}))));
    expect(find.byType(PairingQrImage), findsNothing);
  });
}
