import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/admin_activation_dialog.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';
import 'package:picpos_erp/presentation/widgets/settings/pairing_qr_image.dart';

class _Cloud implements CloudLinkController {
  final Map<String, String> hashes = {};
  final Map<String, String> binds = {};
  final List<Map<String, dynamic>> phones = [];
  final List<String> operations = [];

  @override
  Future<String> adminMobilePasswordHash(String userGlobalId) async => hashes[userGlobalId] ?? '';
  @override
  Future<void> setAdminMobilePassword(String userGlobalId, String password) async {
    hashes[userGlobalId] = await hashMobilePassword(password, iterations: 1000);
    operations.add('password');
  }
  @override
  Future<Map<String, dynamic>> issueAdminPairingCode(String userGlobalId) async {
    operations.add('issue');
    final bind = newPairingBind();
    binds[userGlobalId] = bind;
    return {'code': userGlobalId == 'one' ? 'ABCDEFGH' : 'JKLMNPQR',
      'bind': bind, 'cloudUrl': 'https://example.test',
      'desktopSigningKey': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='};
  }
  @override
  Future<List<Map<String, dynamic>>> listAdminDevices() async => [...phones];
  @override
  Future<void> restoreAdminMobilePasswordHash(String userGlobalId, String hash) async {
    hashes[userGlobalId] = hash;
    operations.add('restore');
  }
  @override
  Future<void> markAdminActivation(String userGlobalId) async { operations.add('mark'); }
  @override
  Future<void> revokeAdminDevice(String deviceId) async { operations.add('revoke'); }
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('activation QR carries canonical secret and closing restores prior hash', (tester) async {
    final cloud = _Cloud()..hashes['first'] = 'old-hash';
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
      onPressed: () => showDialog<void>(context: context, barrierDismissible: false,
        builder: (_) => AdminActivationDialog(controller: cloud, userId: 'first')),
      child: const Text('open'),
    ))));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('كلمة المرور أو التفعيل القديم سيبطل'), findsOneWidget);
    await tester.tap(find.text('متابعة'));
    await tester.pumpAndSettle();
    final qr = tester.widget<PairingQrImage>(find.byKey(const Key('admin_activation_qr')));
    final parsed = CloudPairingQr.parse(qr.data, expected: CloudPairingKind.admin, now: DateTime.now());
    final formatted = tester.widget<SelectableText>(find.byKey(const Key('admin_activation_code'))).data!;
    expect(formatted, matches(RegExp(r'^[A-Z2-9]{4}(-[A-Z2-9]{4}){3}$')));
    expect(canonicalActivationCode(formatted), parsed.act);
    expect(await verifyMobilePassword(parsed.act!, cloud.hashes['first']!), isTrue);
    expect(cloud.operations.take(2), ['password', 'issue']);
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
    expect(cloud.hashes['first'], 'old-hash');
    expect(find.text(formatted), findsNothing);
    expect(find.byKey(const Key('admin_activation_qr')), findsNothing);
  });

  testWidgets('a device proof completes only the matching offer', (tester) async {
    final cloud = _Cloud();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Row(children: [
      Expanded(child: AdminActivationDialog(controller: cloud, userId: 'one')),
      Expanded(child: AdminActivationDialog(controller: cloud, userId: 'two')),
    ]))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('admin_activation_qr')), findsNWidgets(2));
    const id = 'phone-one';
    const publicKey = 'public-key';
    cloud.phones.add({'deviceId': id, 'deviceName': 'Phone One', 'userGlobalId': 'one',
      'devicePublicKey': publicKey, 'deviceKeyProof': computeBindProof(
        bind: cloud.binds['one']!, deviceId: id, devicePublicKey: publicKey,
        cloudCode: 'ABCDEFGH'), 'revoked': false});
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byKey(const Key('admin_activation_qr')), findsOneWidget);
    expect(find.textContaining('Phone One'), findsOneWidget);
  });
}
