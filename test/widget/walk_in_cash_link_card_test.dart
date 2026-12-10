// بطاقةُ «ربط البيع النقدي بعميل نقدي» + «تنبيه الاسم الحرّ» في إعدادات PicPos (ب2):
// تقرأ/تكتب `cash_link_walk_in_sales` و`walk_in_name_match_prompt` (`1`/`0`)،
// وتستدعي إبطالَ مخزَّن «عميل نقدي»، وتسجّل مَن غيّر وما القيمةُ الجديدة،
// وتختفي لغير المدير (`settings_edit`)، وتُعطَّل على جهازٍ عميلٍ بسببه.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart' hide Table;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/audit_providers.dart'
    show activityLoggerProvider;
import 'package:picpos_erp/data/providers/auth_providers.dart'
    show AuthNotifier, AuthState, authProvider, hasPermissionProvider;
import 'package:picpos_erp/data/providers/inventory_providers.dart'
    show isClientModeProvider;
import 'package:picpos_erp/data/providers/repository_providers.dart'
    show settingsRepositoryProvider;
import 'package:picpos_erp/domain/repositories/settings_repository.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/walk_in_cash_link_card.dart';
import 'package:picpos_erp/services/activity_logger.dart';

class _FakeSettings implements ISettingsRepository {
  _FakeSettings(this.store);
  final Map<String, String> store;
  @override
  Future<String?> getSetting(String key) async => store[key];
  @override
  Future<void> saveSetting(String key, String value) async =>
      store[key] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Rec implements ActivityLogger {
  final List<Map<String, Object?>> calls = [];
  @override
  Future<void> log({
    required int? userId,
    required String userName,
    required String action,
    required String entityType,
    int? entityId,
    required String description,
    String? oldValue,
    String? newValue,
    double? amount,
    String? ipAddress,
    String? deviceInfo,
  }) async {
    calls.add({
      'userId': userId,
      'userName': userName,
      'action': action,
      'description': description,
      'old': oldValue,
      'new': newValue,
    });
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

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
  late User user;
  late Role role;

  setUp(() async {
    db = AppDatabase.forTesting();
    final roleId = await db
        .into(db.roles)
        .insert(RolesCompanion.insert(name: 'مدير', isSystemRole: const Value(true)));
    final id = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'boss',
        passwordHash: 'x',
        displayName: 'المدير سامي',
        roleId: Value(roleId)));
    user = await (db.select(db.users)..where((u) => u.id.equals(id))).getSingle();
    role = await db.getRoleById(roleId) as Role;
  });
  tearDown(() => db.close());

  late _Rec rec;
  late int invalidations;

  Future<void> pump(
    WidgetTester t,
    Map<String, String> store, {
    bool canEdit = true,
    bool client = false,
    ThemeData? theme,
    TextDirection dir = TextDirection.rtl,
    double scale = 1.0,
    Size size = const Size(800, 1200),
  }) async {
    rec = _Rec();
    invalidations = 0;
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        settingsRepositoryProvider.overrideWithValue(_FakeSettings(store)),
        hasPermissionProvider.overrideWith((ref, code) async {
          expect(code, PermissionCodes.settingsEdit);
          return canEdit;
        }),
        isClientModeProvider.overrideWithValue(client),
        activityLoggerProvider.overrideWithValue(rec),
        authProvider.overrideWith(() => _Auth(user, role)),
        cashLinkCacheInvalidatorProvider
            .overrideWithValue(() => invalidations++),
      ],
      child: MaterialApp(
        theme: theme,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: Directionality(textDirection: dir, child: child!),
        ),
        home: const Scaffold(
          body: SingleChildScrollView(child: WalkInCashLinkCard()),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  Switch sw(WidgetTester t, String key) => t.widget<Switch>(
      find.descendant(of: find.byKey(Key(key)), matching: find.byType(Switch)));

  testWidgets('المفتاحان غائبان ⇒ مطفآن، والتحذيرُ الثابت ظاهرٌ بنصّه', (t) async {
    await pump(t, {});
    expect(sw(t, 'cash_link_switch').value, isFalse);
    expect(sw(t, 'walk_in_prompt_switch').value, isFalse);
    final w = t.widget<Text>(find.byKey(const Key('cash_link_warning')));
    expect(
        w.data,
        'قيد الاعتماد. لا تفعّله في بيئة حقيقية قبل اعتماد المحاسب. التفعيل يجعل كل بيع نقدي بلا عميل يُسجَّل على سجل «عميل نقدي». إيقافه يرجع السلوك السابق للفواتير الجديدة');
    expect(find.byKey(const Key('walk_in_prompt_warning')), findsOneWidget);
    expect(find.byKey(const Key('cash_link_client_reason')), findsNothing);
  });

  testWidgets('القيمُ المخزَّنة (1/true) تُعرض مشغَّلة، وغيرُها مطفأ', (t) async {
    await pump(t, {'cash_link_walk_in_sales': '1', 'walk_in_name_match_prompt': '0'});
    expect(sw(t, 'cash_link_switch').value, isTrue);
    expect(sw(t, 'walk_in_prompt_switch').value, isFalse);
  });

  testWidgets('المفتاحُ الثاني وحدَه مشغَّل (true)', (t) async {
    await pump(t, {'walk_in_name_match_prompt': 'true'});
    expect(sw(t, 'cash_link_switch').value, isFalse);
    expect(sw(t, 'walk_in_prompt_switch').value, isTrue);
  });

  testWidgets('قيمٌ غيرُ 1/true ⇒ مطفأ', (t) async {
    await pump(t, {'cash_link_walk_in_sales': 'yes', 'walk_in_name_match_prompt': '0'});
    expect(sw(t, 'cash_link_switch').value, isFalse);
    expect(sw(t, 'walk_in_prompt_switch').value, isFalse);
  });

  testWidgets('تبديلُ الربط: يكتب cash_link_walk_in_sales ويُبطل المخزَّن ويسجّل التدقيق',
      (t) async {
    final store = <String, String>{};
    await pump(t, store);
    await t.tap(find.byKey(const Key('cash_link_switch')));
    await t.pumpAndSettle();
    expect(store['cash_link_walk_in_sales'], '1');
    expect(invalidations, 1);
    expect(rec.calls, hasLength(1));
    final c = rec.calls.single;
    expect(c['userId'], user.id);
    expect(c['userName'], 'المدير سامي');
    expect(c['action'], 'settings_change');
    expect(c['description'] as String, contains('cash_link_walk_in_sales'));
    expect(c['old'], '0');
    expect(c['new'], '1');

    await t.tap(find.byKey(const Key('cash_link_switch')));
    await t.pumpAndSettle();
    expect(store['cash_link_walk_in_sales'], '0');
    expect(invalidations, 2);
    expect(rec.calls.last['old'], '1');
    expect(rec.calls.last['new'], '0');
  });

  testWidgets('تبديلُ تنبيه الاسم الحرّ: يكتب مفتاحَه فقط ويسجّل، بلا إبطالِ المخزَّن',
      (t) async {
    final store = <String, String>{};
    await pump(t, store);
    await t.tap(find.byKey(const Key('walk_in_prompt_switch')));
    await t.pumpAndSettle();
    expect(store, {'walk_in_name_match_prompt': '1'});
    expect(invalidations, 0);
    expect(rec.calls.single['description'] as String,
        contains('walk_in_name_match_prompt'));
    expect(rec.calls.single['new'], '1');
  });

  testWidgets('لغير المدير (بلا settings_edit): لا بطاقةَ ولا مفاتيح ولا قراءة', (t) async {
    final store = {'cash_link_walk_in_sales': '1'};
    await pump(t, store, canEdit: false);
    expect(find.byKey(const Key('walk_in_cash_link_card')), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(find.byType(SwitchListTile), findsNothing);
    expect(rec.calls, isEmpty);
    expect(store, {'cash_link_walk_in_sales': '1'});
  });

  testWidgets('جهازٌ عميل: مفتاحُ الربط معطَّلٌ بسببه ولا يكتب شيئاً', (t) async {
    final store = <String, String>{};
    await pump(t, store, client: true);
    expect(t.widget<SwitchListTile>(find.byKey(const Key('cash_link_switch'))).onChanged,
        isNull);
    expect(find.byKey(const Key('cash_link_client_reason')), findsOneWidget);
    await t.tap(find.byKey(const Key('cash_link_switch')), warnIfMissed: false);
    await t.pumpAndSettle();
    expect(store, isEmpty);
    expect(invalidations, 0);
    expect(rec.calls, isEmpty);
  });

  for (final dark in [false, true]) {
    for (final dir in TextDirection.values) {
      testWidgets(
          'تخطيطٌ سليم: ${dark ? 'داكن' : 'فاتح'} · ${dir.name} · خطّ ×1.3 · عرض 360',
          (t) async {
        await pump(
          t,
          {'cash_link_walk_in_sales': '1'},
          theme: dark ? ThemeData.dark() : ThemeData.light(),
          dir: dir,
          scale: 1.3,
          size: const Size(360, 900),
          client: true,
        );
        expect(t.takeException(), isNull);
        expect(find.byKey(const Key('cash_link_warning')), findsOneWidget);
        expect(find.byKey(const Key('cash_link_client_reason')), findsOneWidget);
      });
    }
  }
}
