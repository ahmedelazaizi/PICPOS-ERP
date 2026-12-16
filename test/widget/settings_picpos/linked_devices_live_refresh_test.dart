// D03 (defect 340): the admin-phones list refreshes by itself while the screen
// is open, has a «تحديث» button, flags a phone awaiting trust, and the pairing
// dialog shows the phone the moment it pairs. Every timer stops on close.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/auth_providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/linked_devices_section.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/admin_pair_live_status.dart';
import 'package:picpos_erp/services/api/lan_paired_devices_provider.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';

class _LanFake implements LanPairingService {
  @override
  Future<List<LanPairingDevice>> listDevices() async => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _phone(String id, String name, String status) => {
  'deviceId': id,
  'deviceName': name,
  'userGlobalId': 'u-1',
  'localUserName': 'Alice',
  'revoked': false,
  'keyStatus': status,
  'keyFingerprint': 'AAAA BBBB',
  'devicePublicKey': 'PUB-$id',
};

class _CloudFake implements CloudLinkController {
  /// What the "cloud" lists now; the test changes it between ticks.
  List<Map<String, dynamic>> phones = [];
  int reads = 0;
  bool offline = false;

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
  Future<List<({String globalId, String name})>> adminUsers() async =>
      [(globalId: 'u-1', name: 'Alice')];
  @override
  Future<List<Map<String, dynamic>>> listAdminDevices() async {
    reads++;
    if (offline) throw Exception('offline');
    return [...phones];
  }

  @override
  Future<String> adminMobilePasswordHash(String userGlobalId) async => '';
  @override
  Future<void> setAdminMobilePassword(String userGlobalId, String password) async {}
  @override
  Future<void> restoreAdminMobilePasswordHash(String userGlobalId, String hash) async {}
  @override
  Future<void> markAdminActivation(String userGlobalId) async {}
  @override
  Future<Map<String, dynamic>> issueAdminPairingCode(String userGlobalId) async => {
    'code': 'ABCDEFGH',
    'cloudUrl': 'https://cloud.example.test',
    'desktopSigningKey': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    'bind': 'bind-value',
  };
  @override
  Future<bool> adminRemoteCommandsEnabled() async => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _CloudFake cloud;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1366, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(cloud));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('ld_admin_devices')));
    await tester.tap(find.byKey(const Key('ld_admin_devices')));
    await tester.pumpAndSettle();
  }

  setUp(() => cloud = _CloudFake());

  testWidgets('a phone that pairs later shows up with no action from the user', (tester) async {
    await pump(tester);
    expect(find.text('هواتف الإدارة المقترنة (0)'), findsOneWidget);
    expect(find.text('Pixel Live'), findsNothing);

    cloud.phones = [_phone('p1', 'Pixel Live', 'verified')]; // paired meanwhile
    await tester.pump(adminDevicesRefreshInterval);
    await tester.pump();

    expect(find.text('Pixel Live'), findsOneWidget);
    expect(find.text('هواتف الإدارة المقترنة (1)'), findsOneWidget);
  });

  testWidgets('«تحديث» reads the list at once', (tester) async {
    await pump(tester);
    final before = cloud.reads;
    cloud.phones = [_phone('p1', 'Pixel Now', 'verified')];
    await tester.ensureVisible(find.byKey(const Key('ld_admin_refresh')));
    await tester.tap(find.byKey(const Key('ld_admin_refresh')));
    await tester.pump();
    await tester.pump();
    expect(cloud.reads, greaterThan(before));
    expect(find.text('Pixel Now'), findsOneWidget);
  });

  testWidgets('«بانتظار التوثيق» marks only a phone that is not trusted yet', (tester) async {
    cloud.phones = [
      _phone('ok', 'Trusted', 'verified'),
      _phone('wait', 'Waiting', 'unverified'),
    ];
    await pump(tester);
    expect(find.byKey(const Key('ld_admin_pending_wait')), findsOneWidget);
    expect(find.text('بانتظار التوثيق'), findsOneWidget);
    expect(find.byKey(const Key('ld_admin_pending_ok')), findsNothing);

    cloud.phones = [
      _phone('ok', 'Trusted', 'verified'),
      _phone('wait', 'Waiting', 'verified'), // the owner trusted it meanwhile
    ];
    await tester.pump(adminDevicesRefreshInterval);
    await tester.pump();
    expect(find.byKey(const Key('ld_admin_pending_wait')), findsNothing);
  });

  testWidgets('a failed poll keeps the list on screen', (tester) async {
    cloud.phones = [_phone('p1', 'Pixel Kept', 'verified')];
    await pump(tester);
    expect(find.text('Pixel Kept'), findsOneWidget);

    cloud.offline = true; // the cloud goes away: the next poll throws
    final before = cloud.reads;
    await tester.pump(adminDevicesRefreshInterval);
    await tester.pump();
    expect(cloud.reads, greaterThan(before), reason: 'it did try');
    expect(find.text('Pixel Kept'), findsOneWidget);
    expect(find.text('تعذّر تحميل هواتف الإدارة'), findsNothing);
  });

  testWidgets('the timer stops when the screen closes', (tester) async {
    await pump(tester);
    await tester.pump(adminDevicesRefreshInterval);
    final whileOpen = cloud.reads;
    expect(whileOpen, greaterThan(1), reason: 'it polled while open');

    await tester.pumpWidget(const SizedBox()); // leave the screen
    await tester.pump();
    final atClose = cloud.reads;
    await tester.pump(adminDevicesRefreshInterval * 6);
    expect(cloud.reads, atClose, reason: 'no read after the screen is gone');
  });

  group('activation dialog', () {
    Future<void> openDialog(WidgetTester tester) async {
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alice').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'تفعيل وربط جوال'));
      await tester.tap(find.widgetWithText(FilledButton, 'تفعيل وربط جوال'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('a new manual phone is shown without trusting it', (tester) async {
      await pump(tester);
      await openDialog(tester);
      expect(find.byKey(const Key('admin_activation_qr')), findsOneWidget);
      cloud.phones = [_phone('p9', 'Pixel Fresh', 'unverified')];
      await tester.pump(adminDevicesRefreshInterval);
      await tester.pump();
      expect(find.textContaining('ظهر جهاز جديد: Pixel Fresh'), findsOneWidget);
      expect(find.textContaining('لم يثبت أن الجهاز'), findsOneWidget);
      expect(find.byKey(const Key('admin_activation_qr')), findsOneWidget);
      await tester.tap(find.text('هذا جهازي'));
      await tester.pumpAndSettle();
      final atClose = cloud.reads;
      await tester.pump(adminDevicesRefreshInterval);
      expect(cloud.reads - atClose, 1);
    });

    testWidgets('a phone that was already paired is not announced as new', (tester) async {
      cloud.phones = [_phone('old', 'Old Phone', 'verified')];
      await pump(tester);
      await openDialog(tester);
      expect(find.text('لهذا المستخدم جهاز آخر؛ سيحتاج تفعيلاً جديداً'), findsOneWidget);
      await tester.tap(find.text('متابعة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(adminDevicesRefreshInterval);
      await tester.pump();
      expect(find.textContaining('ظهر جهاز جديد:'), findsNothing);
      expect(find.byKey(const Key('admin_activation_qr')), findsOneWidget);
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
    });
  });
}

Widget _app(CloudLinkController cloud) => ProviderScope(
  overrides: [
    currentUserPermissionsProvider.overrideWith((ref) async => ['system_admin']),
    cloudLinkControllerProvider.overrideWithValue(cloud),
    lanPairedDevicesServiceProvider.overrideWithValue(_LanFake()),
  ],
  child: MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: LinkedDevicesSection(onOpenNetworkMode: () async {}),
      ),
    ),
  ),
);
