// بلاغ «منح فردي لا يتحدث»: الشاشة بالمستودع الحقيقي وقاعدة SQLite في
// الذاكرة (لا مستودع وهمي): مدير النظام يمنح `stock_view` فردياً لمستخدم دوره
// «موظف مخزن» في الفرع الرئيسي، ثم يمنع، ثم يرجع للمجموعة.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/user_branch_permissions_repository_impl.dart';
import 'package:picpos_erp/presentation/user_branch_permissions/screens/user_branch_permissions_screen.dart';

const _code = PermissionCodes.stockView;

void main() {
  late AppDatabase db;
  late int branch;
  late int target;
  late UserBranchPermissionsRepositoryImpl repo;

  setUp(() async {
    db = AppDatabase.forTesting();
    branch = await db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: 'الفرع الرئيسي'));
    final role = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'موظف مخزن', isSystemRole: const Value(true)));
    // الحالة الحيّة: المجموعة العامة بلا دور، ودور «موظف مخزن» على مستوى الفرع،
    // والمنفِّذ مدير نظام بمعرّف غير 1.
    target = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'mahmoud', passwordHash: 'x', displayName: 'mahmoud'));
    await db.setUserBranchAccess(target, [branch]);
    await (db.update(db.userBranchAccess)
          ..where((a) => a.userId.equals(target)))
        .write(UserBranchAccessCompanion(roleId: Value(role)));
    final adminRole = (await db.getAllRoles())
        .firstWhere((r) => r.name == 'مدير النظام')
        .id;
    final owner = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'owner',
        passwordHash: 'x',
        displayName: 'المالك',
        roleId: Value(adminRole)));
    repo = UserBranchPermissionsRepositoryImpl(db, actorId: owner, viaHost: false);
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(1366, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        userBranchPermissionsRepositoryProvider.overrideWithValue(repo),
        ubpBranchOptionsProvider
            .overrideWith((ref) async => [BranchOption(branch, 'الفرع الرئيسي')]),
        ubpRoleOptionsProvider.overrideWith((ref) async => const []),
        canManageUserPermissionsProvider.overrideWithValue(true),
        userBranchGrantsDisabledReasonProvider.overrideWithValue(null),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('ar'),
        builder: (c, w) =>
            Directionality(textDirection: TextDirection.rtl, child: w!),
        home: UserBranchPermissionsScreen(userId: target, userName: 'mahmoud'),
      ),
    ));
    await settle(t);
    await t.enterText(find.byKey(const Key('ubp-search')), _code);
    await settle(t);
  }

  String stateOf(WidgetTester t) => t
      .widgetList<Text>(find.descendant(
          of: find.byKey(const Key('ubp-state-$_code')),
          matching: find.byType(Text)))
      .first
      .data!;

  Future<void> choose(WidgetTester t, String name, String reason) async {
    await t.tap(find.byKey(Key('ubp-toggle-$_code-$name')));
    await settle(t);
    await t.enterText(find.byKey(const Key('ubp-reason-field')), reason);
    await t.pump();
    await t.tap(find.text('تأكيد'));
    await settle(t);
  }

  testWidgets('منح ثم منع ثم إرجاع: تتحدث الشاشة فوراً ويُسجَّل التدقيق',
      (t) async {
    await pump(t);
    expect(stateOf(t), isNot('مسموح فردياً'));

    await choose(t, 'allow', 'موظف مخزني جديد');
    expect(find.text('تم حفظ التغيير'), findsOneWidget);
    expect(stateOf(t), 'مسموح فردياً');
    expect(
        await t.runAsync(() => db.userHasPermission(target, _code,
            branchId: branch)),
        isTrue);

    await choose(t, 'deny', 'إيقاف');
    expect(stateOf(t), 'ممنوع فردياً');

    await choose(t, 'group', 'إرجاع');
    expect(stateOf(t), isNot('ممنوع فردياً'));
    expect(stateOf(t), isNot('مسموح فردياً'));

    final logs = (await t.runAsync(() => db.select(db.fieldAuditLogs).get()))!;
    expect(logs.map((l) => l.newValue), ['allow', 'deny', 'ملغى']);
    expect(logs.map((l) => l.changeReason),
        ['موظف مخزني جديد', 'إيقاف', 'إرجاع']);
  });
}
