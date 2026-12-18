// واجهةُ تفعيل الفوترة الإلكترونية لمدير النظام (الإعدادات › «الفوترة
// الإلكترونية: التفعيل»):
//   (أ) القسمُ ظاهرٌ لمدير النظام والمفتاحُ مطفأ، وغيرُ ظاهرٍ لغيره.
//   (ب) سببٌ فارغٌ أو مرجعُ موافقةٍ فارغٌ ⇒ يُرفض بلا استدعاءٍ للخدمة.
//   (ج) النجاحُ يستدعي `enable` بالقيم ويعرض النتيجة.
//   (د) رفضُ الخدمة (دولةٌ بلا مزوّد) يظهر بنصّه.
//   (و) جهازٌ في وضع العميل ⇒ الأزرارُ معطّلةٌ مع الشرح.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart' hide Table;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/country_profile.dart';
import 'package:picpos_erp/core/config/einvoice_gate.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/e_invoicing_providers.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/settings_picpos_screen.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/einvoice_activation_block.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/settings_nav_rail.dart';
import 'package:picpos_erp/services/e_invoicing/einvoice_gate_reader.dart';
import 'package:picpos_erp/services/e_invoicing/einvoice_master_switch.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends AuthNotifier {
  _Auth(this.user, this.role);
  final User user;
  final Role role;

  @override
  AuthState build() {
    final now = DateTime.now();
    return AuthState(
      userWithRole: UserWithRole(user: user, role: role),
      isAuthenticated: true,
      loginTime: now,
      lastActivity: now,
    );
  }
}

/// يسجّل النداءاتِ ثمّ يمرّرها إلى الخدمة الحقيقيّة.
class _Recording extends EInvoiceMasterSwitch {
  _Recording(super.db);
  final calls = <String>[];
  String? lastReason;
  String? lastApproval;

  @override
  Future<EInvoiceGate> enable({
    required int actorUserId,
    required String reason,
    required String approvalRef,
    DateTime? startAt,
    DateTime? now,
  }) {
    calls.add('enable');
    lastReason = reason;
    lastApproval = approvalRef;
    return super.enable(
        actorUserId: actorUserId,
        reason: reason,
        approvalRef: approvalRef,
        startAt: startAt,
        now: now);
  }

  @override
  Future<EInvoiceGate> disable({
    required int actorUserId,
    required String reason,
    required String approvalRef,
  }) {
    calls.add('disable');
    lastReason = reason;
    lastApproval = approvalRef;
    return super.disable(
        actorUserId: actorUserId, reason: reason, approvalRef: approvalRef);
  }
}

void main() {
  late AppDatabase db;
  late User adminUser, cashierUser;
  late Role adminRole, cashierRole;
  late _Recording sw;

  setUp(() async {
    // The activation section is hidden from the Lite edition (owner decision of
    // 2026-12-18); this test is about the full edition where it exists.
    EffectiveEdition.debugOverride = 'full';
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting();
    Future<(User, Role)> make(String name, String role, bool system) async {
      final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: role, isSystemRole: Value(system)));
      final id = await db.into(db.users).insert(UsersCompanion.insert(
          username: name,
          passwordHash: 'x',
          displayName: name,
          roleId: Value(roleId)));
      return (
        await (db.select(db.users)..where((u) => u.id.equals(id))).getSingle(),
        await db.getRoleById(roleId) as Role,
      );
    }

    (adminUser, adminRole) = await make('adm', 'مدير النظام', true);
    (cashierUser, cashierRole) = await make('cash', 'كاشير', false);
    sw = _Recording(db);
  });

  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  Widget app(Widget home, {required User user, required Role role}) =>
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          authProvider.overrideWith(() => _Auth(user, role)),
          eInvoiceMasterSwitchProvider.overrideWithValue(sw),
          currentUserPermissionsProvider
              .overrideWith((ref) async => const ['system_admin']),
        ],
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

  /// يمرّر الوقتَ الحقيقيَّ كي تكتملَ استعلاماتُ Drift ثمّ يرسم.
  Future<void> settle(WidgetTester tester, {int rounds = 8}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpBlock(WidgetTester tester,
      {bool admin = true}) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => db.getBranches()); // يفتح القاعدة.
    await tester.pumpWidget(app(
      const Scaffold(
        body: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: EInvoiceActivationBlock(),
        ),
      ),
      user: admin ? adminUser : cashierUser,
      role: admin ? adminRole : cashierRole,
    ));
    await settle(tester);
  }

  Future<void> setting(WidgetTester tester, String k, String v) =>
      tester.runAsync(() => db.setSetting(k, v)).then((_) {});

  Future<String?> read(WidgetTester tester, String k) async =>
      await tester.runAsync<String?>(() => db.getSettingValue(k));

  Future<void> openDialog(WidgetTester tester, String buttonKey) async {
    await tester.ensureVisible(find.byKey(Key(buttonKey)));
    await tester.tap(find.byKey(Key(buttonKey)));
    await settle(tester, rounds: 2);
  }

  Future<void> fillDialog(WidgetTester tester,
      {String reason = '', String approval = ''}) async {
    await tester.enterText(find.byKey(const Key('einvoice_reason_field')), reason);
    await tester.enterText(
        find.byKey(const Key('einvoice_approval_field')), approval);
    await tester.pump();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.text('تأكيد'));
    await settle(tester, rounds: 6);
  }

  group('(أ) ظهور القسم', () {
    Future<void> pumpScreen(WidgetTester tester, {required bool admin}) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => db.getBranches());
      await tester.pumpWidget(app(const SettingsPicposScreen(),
          user: admin ? adminUser : cashierUser,
          role: admin ? adminRole : cashierRole));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 100));
        if (find.byType(SettingsNavRail).evaluate().isNotEmpty) break;
      }
      expect(find.byType(SettingsNavRail), findsOneWidget);
    }

    Future<void> dispose(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(seconds: 2));
      }
    }

    /// البحثُ في رأس عمود الإعدادات يصل إلى القسم (قائمةُ التنقّل كسولة).
    Future<void> search(WidgetTester tester, String q) async {
      await tester.enterText(
          find.descendant(
              of: find.byType(SettingsNavRail),
              matching: find.byType(TextField)),
          q);
      await tester.pump();
    }

    final sectionTitle = find.descendant(
        of: find.byType(ListTile),
        matching: find.text('الفوترة الإلكترونية: التفعيل'));

    testWidgets('🔴 مديرُ النظام يراه والمفتاحُ مطفأ (الافتراضيّ)',
        (tester) async {
      expect(await read(tester, kEInvoiceMasterSettingKey), isNull,
          reason: 'مرساة: المفتاحُ مطفأ');
      await pumpScreen(tester, admin: true);
      await search(tester, 'مفتاح رئيسي');
      expect(sectionTitle, findsOneWidget);
      await tester.tap(sectionTitle);
      await settle(tester, rounds: 5);
      expect(find.byType(EInvoiceActivationBlock), findsOneWidget);
      expect(find.byKey(const Key('einvoice_enable_btn')), findsOneWidget);
      await dispose(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('🔴 غيرُ مدير النظام لا يراه', (tester) async {
      await pumpScreen(tester, admin: false);
      await search(tester, 'مفتاح رئيسي');
      expect(sectionTitle, findsNothing);
      expect(find.byType(EInvoiceActivationBlock), findsNothing);
      await dispose(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
  group('(ب) الحقول الإلزاميّة', () {
    testWidgets('🔴 سببٌ فارغٌ ⇒ يُرفض ولا تُستدعى الخدمة', (tester) async {
      await setting(tester, kCountryCodeSettingKey, 'EG');
      await pumpBlock(tester);
      await openDialog(tester, 'einvoice_enable_btn');
      await fillDialog(tester, reason: '   ', approval: 'موافقة-1');
      await confirm(tester);
      expect(find.textContaining('سبب التغيير إلزامي'), findsOneWidget);
      expect(find.byKey(const Key('einvoice_reason_field')), findsOneWidget,
          reason: 'الحوارُ يبقى مفتوحاً ليصحّح المستخدم');
      expect(sw.calls, isEmpty);
      expect(await read(tester, kEInvoiceMasterSettingKey), isNull);
    });

    testWidgets('🔴 مرجعُ موافقةٍ فارغٌ ⇒ يُرفض ولا تُستدعى الخدمة',
        (tester) async {
      await setting(tester, kCountryCodeSettingKey, 'EG');
      await pumpBlock(tester);
      await openDialog(tester, 'einvoice_enable_btn');
      await fillDialog(tester, reason: 'بدء التشغيل', approval: '');
      await confirm(tester);
      expect(find.textContaining('مرجع موافقة إدارة العميل'), findsWidgets);
      expect(sw.calls, isEmpty);
      expect(await read(tester, kEInvoiceMasterSettingKey), isNull);
    });
  });

  group('(ج) النجاح', () {
    testWidgets('🔴 يستدعي enable بالقيم ويعرض النتيجة والتاريخ',
        (tester) async {
      await setting(tester, kCountryCodeSettingKey, 'EG');
      await pumpBlock(tester);
      expect(find.byKey(const Key('einvoice_gate_status')), findsOneWidget);
      expect(find.textContaining('مطفأ'), findsWidgets);

      await openDialog(tester, 'einvoice_enable_btn');
      await fillDialog(tester, reason: 'بدء التشغيل', approval: 'موافقة-55');
      await confirm(tester);

      expect(sw.calls, ['enable']);
      expect(sw.lastReason, 'بدء التشغيل');
      expect(sw.lastApproval, 'موافقة-55');
      expect(find.byKey(const Key('einvoice_result')), findsOneWidget);
      expect(find.textContaining('تم تفعيل'), findsWidgets);
      expect(await read(tester, kEInvoiceMasterSettingKey), 'on');
      // وتتبدّل الأزرارُ والحالةُ وتظهر بياناتُ آخر تغيير.
      expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('einvoice_enable_btn')))
              .onPressed,
          isNull);
      expect(find.byKey(const Key('einvoice_start_at_text')), findsOneWidget);
      expect(find.textContaining('موافقة-55'), findsWidgets);
      expect(find.byKey(const Key('einvoice_last_change')), findsOneWidget);
    });

    testWidgets('الإيقافُ يستدعي disable بالقيم ويطفئ المفتاح', (tester) async {
      await setting(tester, kCountryCodeSettingKey, 'EG');
      await tester.runAsync(() => sw.enable(
          actorUserId: adminUser.id, reason: 'س', approvalRef: 'م'));
      sw.calls.clear();
      await pumpBlock(tester);
      await openDialog(tester, 'einvoice_disable_btn');
      await fillDialog(tester, reason: 'إيقاف مؤقت', approval: 'موافقة-9');
      await confirm(tester);
      expect(sw.calls, ['disable']);
      expect(sw.lastReason, 'إيقاف مؤقت');
      expect(await read(tester, kEInvoiceMasterSettingKey), 'off');
      expect(find.textContaining('تم إيقاف'), findsWidgets);
    });

    testWidgets('اختيارُ الدولة ونوعِ المكلَّف يُحفظان ثمّ يُفعَّل',
        (tester) async {
      await pumpBlock(tester);
      await tester.tap(find.descendant(
          of: find.byKey(const Key('einvoice_country_select')),
          matching: find.text('الأردن')));
      await tester.pump();
      await tester.tap(find.descendant(
          of: find.byKey(const Key('einvoice_kind_select')),
          matching: find.text('مبيعات عامة')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('einvoice_save_profile_btn')));
      await tester.tap(find.byKey(const Key('einvoice_save_profile_btn')));
      await settle(tester, rounds: 5);
      expect(await read(tester, kCountryCodeSettingKey), 'JO');
      expect(await read(tester, kEInvoiceTaxpayerKindSettingKey),
          TaxpayerKind.generalSales.storageValue);
    });
  });

  group('(د) رفضُ الخدمة يُعرَض بنصّه', () {
    testWidgets('🔴 دولةٌ بلا مزوّد ⇒ سببُ الرفض كما في الخدمة',
        (tester) async {
      await setting(tester, kCountryCodeSettingKey, 'IQ');
      await pumpBlock(tester);
      await openDialog(tester, 'einvoice_enable_btn');
      await fillDialog(tester, reason: 'محاولة', approval: 'موافقة-1');
      await confirm(tester);
      expect(sw.calls, ['enable'], reason: 'الخدمةُ هي من يرفض لا الواجهة');
      expect(find.textContaining('ملف دولة هذه الشركة لا يعرّف فوترة إلكترونية'),
          findsWidgets);
      expect(await read(tester, kEInvoiceMasterSettingKey), isNull);
    });

    testWidgets('🔴 غيرُ مدير النظام يصل إلى الخدمة فتُرفض بنصّها',
        (tester) async {
      await setting(tester, kCountryCodeSettingKey, 'EG');
      await pumpBlock(tester, admin: false);
      await openDialog(tester, 'einvoice_enable_btn');
      await fillDialog(tester, reason: 'س', approval: 'م');
      await confirm(tester);
      expect(find.textContaining('لمدير النظام وحده'), findsWidgets);
      expect(await read(tester, kEInvoiceMasterSettingKey), isNull);
    });
  });

  group('(و) وضعُ العميل', () {
    testWidgets('🔴 الأزرارُ معطّلةٌ ويُشرح أنّ التفعيل من المضيف',
        (tester) async {
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      await setting(tester, kCountryCodeSettingKey, 'EG');
      await pumpBlock(tester);
      for (final k in [
        'einvoice_enable_btn',
        'einvoice_disable_btn',
        'einvoice_save_profile_btn'
      ]) {
        final b = find.byKey(Key(k));
        expect(b, findsOneWidget, reason: k);
        final w = tester.widget(b);
        final onPressed = w is FilledButton
            ? w.onPressed
            : (w as OutlinedButton).onPressed;
        expect(onPressed, isNull, reason: '$k معطّل على جهاز العميل');
      }
      expect(find.byKey(const Key('einvoice_client_note')), findsOneWidget);
      expect(find.textContaining('المضيف'), findsWidgets);
      expect(sw.calls, isEmpty);
    });

    testWidgets('المضيفُ (standalone) غيرُ معطّل', (tester) async {
      await setting(tester, kCountryCodeSettingKey, 'EG');
      await pumpBlock(tester);
      expect(find.byKey(const Key('einvoice_client_note')), findsNothing);
      expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('einvoice_enable_btn')))
              .onPressed,
          isNotNull);
    });
  });

  test('القراءةُ الحيّة: المفتاحُ مطفأٌ افتراضاً', () async {
    expect((await readEInvoiceGate(db.getSettingValue)).effective, isFalse);
  });
}
