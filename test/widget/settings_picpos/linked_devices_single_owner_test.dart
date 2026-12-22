// CON-Z (الدفعة 4): جهازُ الكاشير (pos) والمخازن يظهران في بطاقتيهما فقط؛
// القائمةُ العامة تستثنيهما فلا زرّا «إلغاء الربط» لجهازٍ واحد؛ و«إقران كاشير»
// يمرّ بالحوار الموحَّد بنوعٍ مضبوطٍ مسبقاً؛ ولا نصَّ «قريباً» في الشاشة.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/database/database.dart' as db;
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/linked_devices_section.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/linked_device_state.dart';
import 'package:picpos_erp/presentation/widgets/settings/lan_pairing_dialog.dart';
import 'package:picpos_erp/services/api/lan_paired_devices_provider.dart';
import 'package:picpos_erp/services/api/lan_pairing_service.dart';
import 'package:picpos_erp/services/cloud_sync/cloud_link_controller.dart';

class _SignedIn extends AuthNotifier {
  @override
  AuthState build() => AuthState(
        isAuthenticated: true,
        userWithRole: db.UserWithRole(
          user: db.User(
            id: 7, username: 'admin', passwordHash: '', passwordSalt: '',
            displayName: 'Admin', defaultScreen: '0', isLocked: false,
            isActive: true, discountLimitIsPercent: true,
            forcePasswordChange: false, createdAt: DateTime(2026, 1, 1),
            rowVersion: 1,
          ),
        ),
      );
}

/// خدمةٌ حقيقيةٌ بلا قاعدة؛ القائمةُ وحدَها مفروضة.
class _Lan extends LanPairingService {
  _Lan(this.devices) : super.forTesting(installSecret: 's' * 43);
  final List<LanPairingDevice> devices;

  @override
  Future<List<LanPairingDevice>> listDevices() async => devices;
}

class _Cloud implements CloudLinkController {
  @override
  Future<CloudLinkView> load({bool includeSecret = true}) async =>
      const CloudLinkView(
        enabled: false,
        url: '',
        linkId: '',
        hasSecret: false,
        intervalMinutes: 5,
        lastSyncAt: null,
        posted: 0,
        conflicts: [],
      );

  @override
  Future<List<CloudRepDeviceView>?> listRepDevices() async => null;
  @override
  Future<List<({String globalId, String name})>> adminUsers() async => [];
  @override
  Future<List<Map<String, dynamic>>> listAdminDevices() async => [];
  @override
  Future<bool> adminRemoteCommandsEnabled() async => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LanPairingDevice _dev(String id, String? kind, {bool revoked = false}) =>
    LanPairingDevice(
      deviceId: id,
      name: 'dev-$id',
      pairedAt: DateTime(2026, 8, 1),
      lastSeenAt: DateTime(2026, 9, 1),
      ip: '10.0.0.5',
      revoked: revoked,
      legacySeen: false,
      deviceKind: kind,
      branchId: kind == null ? null : 1,
    );

Widget _app(Widget home, List<dynamic> overrides) => ProviderScope(
      overrides: overrides.cast(),
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    );

/// أزرارُ «إلغاء الربط» التي مفتاحُها يحمل معرّفَ الجهاز.
Finder _revokeButtonsOf(String deviceId) => find.byWidgetPredicate((w) {
      if (w is! LinkedDeviceRevokeButton) return false;
      final k = w.buttonKey;
      return k is ValueKey && '${k.value}'.endsWith('revoke_$deviceId');
    });

void main() {
  group('القائمةُ العامة (وحدة)', () {
    test('تستثني pos والمخازن وتُبقي ما سواهما والمُلغى', () {
      final out = generalPairedDevices([
        _dev('pos-1', 'pos'),
        _dev('wh-1', 'warehouse'),
        _dev('cl-1', 'client'),
        _dev('old', null, revoked: true),
        const LanPairingDevice(
            deviceId: 'legacy',
            name: 'x',
            pairedAt: null,
            lastSeenAt: null,
            ip: null,
            revoked: false,
            legacySeen: true),
      ]);
      expect([for (final d in out) d.deviceId], ['cl-1', 'old']);
    });
  });

  group('الشاشة', () {
    Future<void> pump(WidgetTester tester, List<LanPairingDevice> devices) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(
        Scaffold(
          body: SingleChildScrollView(
            child: LinkedDevicesSection(onOpenNetworkMode: () async {}),
          ),
        ),
        [
          authProvider.overrideWith(_SignedIn.new),
          currentUserPermissionsProvider
              .overrideWith((ref) async => ['system_admin']),
          lanPairedDevicesServiceProvider.overrideWithValue(_Lan(devices)),
          cloudLinkControllerProvider.overrideWithValue(_Cloud()),
        ],
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('بعد إقران جهاز pos واحد: زرُّ إلغاء الربط له = 1 وفي بطاقة الكاشير',
        (tester) async {
      await pump(tester, [_dev('pos-1', 'pos'), _dev('cl-1', 'client')]);
      expect(_revokeButtonsOf('pos-1'), findsOneWidget);
      expect(find.byKey(const Key('cd_revoke_pos-1')), findsOneWidget);
      expect(find.byKey(const Key('ld_lan_pos-1')), findsNothing);
      expect(find.byKey(const Key('ld_lan_revoke_pos-1')), findsNothing);
      // الجهازُ غيرُ المرتبط ببطاقةٍ يبقى في القائمة العامة.
      expect(find.byKey(const Key('ld_lan_cl-1')), findsOneWidget);
    });

    testWidgets('حالةُ «ملغى» واحدةٌ في الصفوف كلِّها (بلا «مُلغى»)',
        (tester) async {
      await pump(tester, [
        _dev('pos-1', 'pos', revoked: true),
        _dev('cl-1', 'client', revoked: true),
      ]);
      expect(find.byType(LinkedDeviceRevokedBadge), findsNWidgets(2));
      expect(find.text('مُلغى'), findsNothing);
    });

    testWidgets('لا نصَّ «قريباً» ولا «قيد الإنشاء» في الشاشة', (tester) async {
      await pump(tester, [_dev('pos-1', 'pos')]);
      expect(find.textContaining('قريباً', skipOffstage: false), findsNothing);
      expect(find.textContaining('قيد الإنشاء', skipOffstage: false), findsNothing);
    });
  });

  group('إقران كاشير عبر الحوار الموحَّد', () {
    Future<void> pumpLauncher(WidgetTester tester, AppDatabase db,
        {String? presetKind}) async {
      await tester.pumpWidget(_app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const Key('launch'),
              onPressed: () =>
                  LanPairingDialog.showServer(context,
                  presetKind: presetKind,
                  branchPrompt:
                      presetKind == null ? null : 'اختر فرع الكاشير'),
              child: const Text('go'),
            ),
          ),
        ),
        [databaseProvider.overrideWithValue(db)],
      ));
      await tester.tap(find.byKey(const Key('launch')));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(AlertDialog).evaluate().isNotEmpty) break;
      }
    }

    Future<AppDatabase> seeded(WidgetTester tester) async {
      final db = AppDatabase.forTesting();
      addTearDown(() => tester.runAsync(db.close));
      await tester.runAsync(() => db.into(db.branches).insert(
          BranchesCompanion.insert(name: 'الفرع الرئيسي')));
      return db;
    }

    testWidgets('«إقران كاشير» يطلب الفرعَ بنوعٍ مضبوط دون قائمة الأنواع',
        (tester) async {
      final db = await seeded(tester);
      await pumpLauncher(tester, db, presetKind: 'pos');
      expect(find.text('إقران كاشير'), findsOneWidget);
      expect(find.byKey(const Key('lan_pairing_preset_kind')), findsOneWidget);
      expect(find.text('اختر فرع الكاشير'), findsOneWidget,
          reason: 'المحطة/الفرع مطلوبٌ بنصِّ البطاقة');
      expect(find.byType(RadioListTile<String>), findsNothing,
          reason: 'النوعُ مضبوطٌ مسبقاً: لا اختيارَ بين الأنواع');
      expect(find.text('الفرع'), findsWidgets, reason: 'يطلب الفرع');
      final next = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'متابعة'));
      expect(next.onPressed, isNull, reason: 'لا متابعةَ قبل اختيار الفرع');
    });

    testWidgets('المسارُ العام نفسُه يعرض الأنواعَ (فلا مساران بنتيجتين)',
        (tester) async {
      final db = await seeded(tester);
      await pumpLauncher(tester, db);
      // 3 أنواع: كاشير وفرع ومخزن (نوع «كونسول المرآة» لم يعد معروضاً).
      expect(find.byType(RadioListTile<String>), findsNWidgets(3));
      expect(find.byKey(const Key('lan_pairing_preset_kind')), findsNothing);
    });

    test('بطاقةُ الكاشير تفتح الحوارَ الموحَّد ولا تصدر رمزاً بنفسها (حارسُ مصدر)', () {
      final src = File(
              'lib/presentation/settings_picpos/screens/linked_devices_section.dart')
          .readAsStringSync();
      expect(src, contains('LanPairingDialog.showServer(context,'));
      expect(src, contains("presetKind: 'pos'"));
      expect(src, contains("tr('اختر فرع الكاشير')"));
      expect(src, isNot(contains('issueLanPairingCode')));
      expect(src, isNot(contains('قريباً')));
    });
  });
}
