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
  @override
  Future<CloudLinkView> load({bool includeSecret = true}) async => const CloudLinkView(
    enabled: true, url: 'https://example.test', linkId: 'link',
    hasSecret: true, intervalMinutes: 5, posted: 0, conflicts: [],
  );
  @override
  Future<List<CloudRepDeviceView>?> listRepDevices() async => [];
  @override
  Future<List<({String globalId, String name})>> adminUsers() async =>
      [(globalId: 'u-1', name: 'Alice')];
  @override
  Future<List<Map<String, dynamic>>> listAdminDevices() async => [];
  @override
  Future<bool> adminRemoteCommandsEnabled() async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('admin activation and pairing have one entry point', (tester) async {
    tester.view.physicalSize = const Size(1366, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserPermissionsProvider.overrideWith((ref) async => ['system_admin']),
        cloudLinkControllerProvider.overrideWithValue(_CloudFake()),
        lanPairedDevicesServiceProvider.overrideWithValue(_LanFake()),
      ],
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: LinkedDevicesSection(onOpenNetworkMode: () async {}),
      ))),
    ));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'تفعيل وربط جوال'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'تفعيل تطبيق الإدارة'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'ربط جوال'), findsNothing);
  });
}
