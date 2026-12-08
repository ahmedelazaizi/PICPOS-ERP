// مفاتيحُ المساعد الذكي الثلاثة وقسمُها في الإعدادات (د-4):
//   (أ) القراءةُ النقيّة: الافتراضيّاتُ، القيمُ غيرُ المعروفة، فشلُ القراءة ⇒ مطفأ.
//   (ب) الخدمةُ: الكتابةُ لمدير النظام وحدَه، وتدوينُ التغيير، ورفضُ غير المعروف.
//   (ج) مفاتيحُ إصدارٍ: لا تُكتب عبر API.
//   (د) القسمُ يظهر لمدير النظام فقط، والمفاتيحُ تُقرأ وتُكتب بأمان.
//   (هـ) جهازُ العميل: الأزرارُ معطّلةٌ مع الشرح.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart' hide Table;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/config/assistant_gate.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/settings_picpos/screens/settings_picpos_screen.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/assistant_settings_block.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/settings_nav_rail.dart';
import 'package:picpos_erp/services/assistant/assistant_settings_service.dart';
import 'package:picpos_erp/services/network_service.dart';
import 'package:picpos_erp/services/sync/host_owned_setting_keys.dart';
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

void main() {
  late AppDatabase db;
  late User adminUser, cashierUser;
  late Role adminRole, cashierRole;
  late AssistantSettingsService svc;

  setUp(() async {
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
    svc = AssistantSettingsService(db);
  });

  tearDown(() async {
    NetworkService.instance.debugSetModeForTests(NetworkMode.standalone);
    await db.close();
  });

  group('(أ) القراءةُ النقيّة', () {
    Future<String?> Function(String) fake(Map<String, String?> m) =>
        (k) async => m[k];

    test('🔴 الغيابُ ⇒ مفعَّلٌ محلّياً، السحابيُّ والتسجيلُ مطفآن', () async {
      final s = await readAssistantSettings(fake({}));
      expect(s.enabled, isTrue);
      expect(s.cloudEnabled, isFalse);
      expect(s.logEnabled, isFalse);
      expect(s, AssistantSettings.defaults);
    });

    test('🔴 قيمٌ غيرُ معروفةٍ ⇒ مطفأ ولا استثناء', () async {
      final s = await readAssistantSettings(fake({
        kAssistantEnabledSettingKey: 'maybe',
        kAssistantCloudEnabledSettingKey: '???',
        kAssistantLogEnabledSettingKey: 'yes',
      }));
      expect(s, AssistantSettings.off);
    });

    test('أشكالُ التشغيل المعروفة (true/on/1) والإيقاف', () async {
      final on = await readAssistantSettings(fake({
        kAssistantEnabledSettingKey: 'on',
        kAssistantCloudEnabledSettingKey: 'TRUE',
        kAssistantLogEnabledSettingKey: '1',
      }));
      expect(on, const AssistantSettings(
          enabled: true, cloudEnabled: true, logEnabled: true));
      final off = await readAssistantSettings(fake({
        kAssistantEnabledSettingKey: 'false',
        kAssistantCloudEnabledSettingKey: 'off',
      }));
      expect(off.enabled, isFalse);
      expect(off.cloudEnabled, isFalse);
    });

    test('🔴 فشلُ القراءة ⇒ مطفأ ولا يرمي', () async {
      final s = await readAssistantSettings((_) async => throw StateError('x'));
      expect(s, AssistantSettings.off);
    });

    test('السحابيُّ والتسجيلُ لا يعملان والرئيسيُّ مطفأ', () {
      const s = AssistantSettings(
          enabled: false, cloudEnabled: true, logEnabled: true);
      expect(s.cloudEffective, isFalse);
      expect(s.logEffective, isFalse);
    });
  });

  group('(ب) الخدمة', () {
    test('🔴 مديرُ النظام يكتب ويقرأ ويُدوَّن التغيير', () async {
      final s = await svc.setFlag(
          actorUserId: adminUser.id,
          key: kAssistantCloudEnabledSettingKey,
          value: true);
      expect(s.cloudEnabled, isTrue);
      expect(await db.getSettingValue(kAssistantCloudEnabledSettingKey), 'true');
      final logs = await (db.select(db.activityLogs)
            ..where((a) => a.action.equals('assistant_setting_changed')))
          .get();
      expect(logs, hasLength(1));
      expect(logs.single.newValue, 'true');
      expect(logs.single.description, contains(kAssistantCloudEnabledSettingKey));
    });

    test('🔴 غيرُ المدير يُرفَض ولا يُكتب شيءٌ ولا يُدوَّن', () async {
      await expectLater(
          svc.setFlag(
              actorUserId: cashierUser.id,
              key: kAssistantEnabledSettingKey,
              value: false),
          throwsA(isA<AssistantSettingsDenied>()
              .having((e) => e.code, 'code', 'not_system_admin')));
      expect(await db.getSettingValue(kAssistantEnabledSettingKey), isNull);
      final logs = await db.select(db.activityLogs).get();
      expect(logs.where((l) => l.action == 'assistant_setting_changed'), isEmpty);
    });

    test('مفتاحٌ غيرُ معروفٍ يُرفَض', () async {
      await expectLater(
          svc.setFlag(
              actorUserId: adminUser.id, key: 'einvoice_master', value: true),
          throwsA(isA<AssistantSettingsDenied>()
              .having((e) => e.code, 'code', 'unknown_key')));
      expect(await db.getSettingValue('einvoice_master'), isNull);
    });

    test('القراءةُ الحيّة: الافتراضيُّ مفعَّلٌ محلّياً', () async {
      expect(await svc.read(), AssistantSettings.defaults);
    });
  });

  group('(ج) مفاتيحُ إصدار', () {
    test('🔴 الثلاثةُ لا تُكتب عبر API (نمطُ einvoice_master)', () {
      for (final k in kAssistantSettingKeys) {
        expect(isEditionConfigSettingKey(k), isTrue, reason: k);
      }
      expect(isEditionConfigSettingKey('assistant_other'), isFalse);
    });
  });

  Widget app(Widget home, {required User user, required Role role}) =>
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          authProvider.overrideWith(() => _Auth(user, role)),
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

  Future<void> settle(WidgetTester tester, {int rounds = 8}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpBlock(WidgetTester tester, {bool admin = true}) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => db.getBranches());
    await tester.pumpWidget(app(
      const Scaffold(
        body: SingleChildScrollView(
          padding: EdgeInsets.all(16),
          child: AssistantSettingsBlock(),
        ),
      ),
      user: admin ? adminUser : cashierUser,
      role: admin ? adminRole : cashierRole,
    ));
    await settle(tester);
  }

  Future<String?> read(WidgetTester tester, String k) async =>
      await tester.runAsync<String?>(() => db.getSettingValue(k));

  Finder switchOf(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(Row)).first,
      matching: find.byType(Switch));

  group('(د) القسمُ في الإعدادات', () {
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

    Future<void> search(WidgetTester tester, String q) async {
      await tester.enterText(
          find.descendant(
              of: find.byType(SettingsNavRail),
              matching: find.byType(TextField)),
          q);
      await tester.pump();
    }

    final sectionTitle = find.descendant(
        of: find.byType(ListTile), matching: find.text('المساعد الذكي'));

    testWidgets('🔴 مديرُ النظام يراه ويفتحه', (tester) async {
      await pumpScreen(tester, admin: true);
      await search(tester, 'مساعد');
      expect(sectionTitle, findsOneWidget);
      await tester.tap(sectionTitle);
      await settle(tester, rounds: 5);
      expect(find.byType(AssistantSettingsBlock), findsOneWidget);
      await dispose(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('🔴 غيرُ مدير النظام لا يراه', (tester) async {
      await pumpScreen(tester, admin: false);
      await search(tester, 'مساعد');
      expect(sectionTitle, findsNothing);
      expect(find.byType(AssistantSettingsBlock), findsNothing);
      await dispose(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('🔴 المفاتيحُ الثلاثةُ تُعرَض بحالاتها الافتراضيّة وتُكتب',
        (tester) async {
      await pumpBlock(tester);
      expect(find.byKey(const Key('assistant_settings_block')), findsOneWidget);
      expect(tester.widget<Switch>(switchOf('المساعد الذكي')).value, isTrue);
      expect(tester.widget<Switch>(switchOf('الصياغة السحابية')).value, isFalse);
      expect(tester.widget<Switch>(switchOf('تسجيل الأسئلة')).value, isFalse);
      // الشرحُ الصريح للخصوصيّة.
      expect(find.textContaining('لا بيانات الشركة'), findsOneWidget);
      expect(find.textContaining('يراه مدير النظام فقط'), findsOneWidget);

      await tester.tap(switchOf('الصياغة السحابية'));
      await settle(tester, rounds: 5);
      expect(await read(tester, kAssistantCloudEnabledSettingKey), 'true');
      expect(tester.widget<Switch>(switchOf('الصياغة السحابية')).value, isTrue);
      expect(find.byKey(const Key('assistant_settings_result')), findsOneWidget);

      await tester.tap(switchOf('تسجيل الأسئلة'));
      await settle(tester, rounds: 5);
      expect(await read(tester, kAssistantLogEnabledSettingKey), 'true');

      await tester.tap(switchOf('المساعد الذكي'));
      await settle(tester, rounds: 5);
      expect(await read(tester, kAssistantEnabledSettingKey), 'false');
      expect(tester.widget<Switch>(switchOf('المساعد الذكي')).value, isFalse);
      // الرئيسيُّ مطفأ ⇒ السحابيُّ والتسجيلُ لا يُعدَّلان.
      expect(tester.widget<Switch>(switchOf('الصياغة السحابية')).onChanged,
          isNull);
    }, timeout: const Timeout(Duration(minutes: 3)));

    testWidgets('🔴 قيمةٌ مخزَّنةٌ غيرُ معروفةٍ لا تكسر القسم', (tester) async {
      await tester.runAsync(
          () => db.setSetting(kAssistantEnabledSettingKey, 'garbage'));
      await pumpBlock(tester);
      expect(tester.takeException(), isNull);
      expect(tester.widget<Switch>(switchOf('المساعد الذكي')).value, isFalse);
    });

    testWidgets('🔴 غيرُ المدير يصل إلى الخدمة فتُرفض بنصّها', (tester) async {
      await pumpBlock(tester, admin: false);
      await tester.tap(switchOf('الصياغة السحابية'));
      await settle(tester, rounds: 5);
      expect(find.textContaining('لمدير النظام وحده'), findsWidgets);
      expect(await read(tester, kAssistantCloudEnabledSettingKey), isNull);
    });
  });

  group('(هـ) وضعُ العميل', () {
    testWidgets('🔴 الأزرارُ معطّلةٌ ويُشرح السبب', (tester) async {
      NetworkService.instance.debugSetModeForTests(NetworkMode.client);
      await pumpBlock(tester);
      for (final t in ['المساعد الذكي', 'الصياغة السحابية', 'تسجيل الأسئلة']) {
        expect(tester.widget<Switch>(switchOf(t)).onChanged, isNull, reason: t);
      }
      expect(find.byKey(const Key('assistant_client_note')), findsOneWidget);
    });
  });
}
