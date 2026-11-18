// S3: the admin phones list shows whether THIS desktop trusts each phone's key,
// offers «تأكيد البصمة» only for an unverified (manually paired) phone with the
// exact key/fingerprint that was shown, and revokes through the controller.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/linked_devices_section.dart';
import 'package:picpos_erp/services/api/lan_paired_devices_provider.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';

class _LanFake implements LanPairingService {
  @override
  Future<List<LanPairingDevice>> listDevices() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CloudFake implements CloudLinkController {
  final confirmed = <Map<String, String>>[];
  final revoked = <String>[];

  @override
  Future<CloudLinkView> load({bool includeSecret = true}) async => const CloudLinkView(
    enabled: true,
    url: 'https://example.test',
    linkId: 'link',
    hasSecret: true,
    intervalMinutes: 5,
    posted: 0,
    conflicts: [],
  );
  @override
  Future<List<CloudRepDeviceView>?> listRepDevices() async => [];
  @override
  Future<List<({String globalId, String name})>> adminUsers() async => [];
  @override
  Future<List<Map<String, dynamic>>> listAdminDevices() async => [
    {
      'deviceId': 'qr-1',
      'deviceName': 'Pixel QR',
      'userGlobalId': 'u-1',
      'revoked': false,
      'keyStatus': 'verified',
      'keyFingerprint': 'AAAA BBBB',
      'devicePublicKey': 'PUB-QR',
    },
    {
      'deviceId': 'man-1',
      'deviceName': 'Pixel manual',
      'userGlobalId': 'u-2',
      'revoked': false,
      'keyStatus': 'unverified',
      'keyFingerprint': 'CCCC DDDD',
      'devicePublicKey': 'PUB-MANUAL',
    },
    {
      'deviceId': 'old-1',
      'deviceName': 'Old app',
      'userGlobalId': 'u-3',
      'revoked': false,
      'keyStatus': 'noKey',
    },
  ];
  @override
  Future<void> confirmAdminDeviceFingerprint({
    required String deviceId,
    required String userGlobalId,
    required String publicKey,
    required String fingerprint,
  }) async => confirmed.add({
    'deviceId': deviceId,
    'userGlobalId': userGlobalId,
    'publicKey': publicKey,
    'fingerprint': fingerprint,
  });
  @override
  Future<void> revokeAdminDevice(String deviceId) async => revoked.add(deviceId);
  // Kill switch of the admin commands (default: on, like a fresh install).
  bool remoteCommandsOn = true;

  @override
  Future<bool> adminRemoteCommandsEnabled() async => remoteCommandsOn;

  @override
  Future<void> setAdminRemoteCommandsEnabled(bool enabled) async => remoteCommandsOn = enabled;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<_CloudFake> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1366, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cloud = _CloudFake();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserPermissionsProvider.overrideWith((ref) async => ['system_admin']),
          cloudLinkControllerProvider.overrideWithValue(cloud),
          lanPairedDevicesServiceProvider.overrideWithValue(_LanFake()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: LinkedDevicesSection(onOpenNetworkMode: () async {})),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ld_admin_devices')));
    await tester.tap(find.byKey(const Key('ld_admin_devices')));
    await tester.pumpAndSettle();
    return cloud;
  }

  testWidgets('shows each phone key status with its fingerprint', (tester) async {
    await pump(tester);
    expect(find.textContaining('جهاز موثَّق'), findsOneWidget);
    expect(find.textContaining('AAAA BBBB'), findsOneWidget);
    expect(find.textContaining('غير موثَّق — لا أوامر قبل تأكيد البصمة'), findsOneWidget);
    expect(find.textContaining('CCCC DDDD'), findsOneWidget);
    expect(find.textContaining('بلا مفتاح جهاز'), findsOneWidget);
  });

  testWidgets('«تأكيد البصمة» appears only for the unverified phone', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('ld_admin_confirm_man-1')), findsOneWidget);
    expect(find.byKey(const Key('ld_admin_confirm_qr-1')), findsNothing);
    expect(find.byKey(const Key('ld_admin_confirm_old-1')), findsNothing);
  });

  testWidgets('confirming passes the exact shown key and fingerprint to the controller', (tester) async {
    final cloud = await pump(tester);
    await tester.ensureVisible(find.byKey(const Key('ld_admin_confirm_man-1')));
    await tester.tap(find.byKey(const Key('ld_admin_confirm_man-1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('CCCC DDDD'), findsWidgets);
    expect(cloud.confirmed, isEmpty, reason: 'nothing is trusted before the explicit confirmation');
    await tester.tap(find.byType(ElevatedButton).last);
    await tester.pumpAndSettle();
    expect(cloud.confirmed, [
      {'deviceId': 'man-1', 'userGlobalId': 'u-2', 'publicKey': 'PUB-MANUAL', 'fingerprint': 'CCCC DDDD'},
    ]);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('cancelling the confirmation trusts nothing', (tester) async {
    final cloud = await pump(tester);
    await tester.ensureVisible(find.byKey(const Key('ld_admin_confirm_man-1')));
    await tester.tap(find.byKey(const Key('ld_admin_confirm_man-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextButton).last);
    await tester.pumpAndSettle();
    expect(cloud.confirmed, isEmpty);
  });

  testWidgets('revoke goes through the controller (local-first lives there)', (tester) async {
    final cloud = await pump(tester);
    await tester.ensureVisible(find.byKey(const Key('ld_admin_revoke_qr-1')));
    await tester.tap(find.byKey(const Key('ld_admin_revoke_qr-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ElevatedButton).last);
    await tester.pumpAndSettle();
    expect(cloud.revoked, ['qr-1']);
    await tester.pump(const Duration(seconds: 6));
  });
}
