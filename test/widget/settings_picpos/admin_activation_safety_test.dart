import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/admin_activation_dialog.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';

class _Cloud implements CloudLinkController {
  final String user;
  _Cloud(this.user);
  String hash = '';
  bool failRestore = false;
  bool marked = false;
  Completer<void>? pollGate;
  final phones = <Map<String, dynamic>>[];

  @override
  Future<String> adminMobilePasswordHash(String userGlobalId) async => hash;
  @override
  Future<void> setAdminMobilePassword(String userGlobalId, String password) async { hash = 'new-hash'; }
  @override
  Future<void> restoreAdminMobilePasswordHash(String userGlobalId, String previous) async {
    hash = previous;
    if (failRestore) throw StateError('offline');
  }
  @override
  Future<List<Map<String, dynamic>>> listAdminDevices() async {
    await pollGate?.future;
    return [...phones];
  }
  @override
  Future<Map<String, dynamic>> issueAdminPairingCode(String userGlobalId) async => {
    'code': 'ABCDEFGH', 'bind': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA',
    'cloudUrl': 'https://example.test',
    'desktopSigningKey': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
  };
  @override
  Future<void> markAdminActivation(String userGlobalId) async { marked = true; }
  @override
  Future<void> revokeAdminDevice(String deviceId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _open(WidgetTester tester, _Cloud cloud) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) => TextButton(
    onPressed: () => showDialog<void>(context: context, barrierDismissible: false,
      builder: (_) => AdminActivationDialog(controller: cloud, userId: cloud.user)),
    child: const Text('open'),
  )))));
  await tester.tap(find.text('open'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

void main() {
  testWidgets('manual device stays unverified and does not hide QR', (tester) async {
    final cloud = _Cloud('manual');
    await _open(tester, cloud);
    expect(find.byKey(const Key('admin_activation_qr')), findsOneWidget);
    cloud.phones.add({'deviceId': 'manual-phone', 'deviceName': 'Manual Phone',
      'userGlobalId': cloud.user, 'revoked': false});
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.textContaining('ظهر جهاز جديد: Manual Phone'), findsOneWidget);
    expect(find.textContaining('لم يثبت أن الجهاز'), findsOneWidget);
    expect(find.byKey(const Key('admin_activation_qr')), findsOneWidget);
    expect(cloud.marked, isFalse);
    expect(find.text('هذا جهازي'), findsOneWidget);
    expect(find.text('إلغاء'), findsOneWidget);
  });

  testWidgets('failed cloud restoration keeps previous hash and reports failure', (tester) async {
    final cloud = _Cloud('restore')..hash = 'previous-hash';
    await _open(tester, cloud);
    await tester.tap(find.text('متابعة'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    cloud.failRestore = true;
    await tester.tap(find.text('إغلاق'));
    await tester.pump();
    expect(cloud.hash, 'previous-hash');
    expect(find.text('تعذّرت استعادة التفعيل؛ أعد المحاولة'), findsOneWidget);
    cloud.failRestore = false;
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
  });

  testWidgets('closing while a poll is pending restores the previous hash', (tester) async {
    final cloud = _Cloud('race');
    await _open(tester, cloud);
    cloud.pollGate = Completer<void>();
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('إغلاق'));
    await tester.pumpAndSettle();
    expect(cloud.hash, isEmpty);
    cloud.pollGate!.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('confirming the matching device retains activation', (tester) async {
    final cloud = _Cloud('paired');
    await _open(tester, cloud);
    const bind = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
    cloud.phones.add({'deviceId': 'phone', 'deviceName': 'Phone',
      'userGlobalId': cloud.user, 'revoked': false, 'devicePublicKey': 'public',
      'deviceKeyProof': computeBindProof(bind: bind, deviceId: 'phone',
        devicePublicKey: 'public', cloudCode: 'ABCDEFGH')});
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.byKey(const Key('admin_activation_qr')), findsNothing);
    await tester.tap(find.text('هذا جهازي'));
    await tester.pumpAndSettle();
    expect(cloud.marked, isTrue);
    expect(cloud.hash, 'new-hash');
  });
}
