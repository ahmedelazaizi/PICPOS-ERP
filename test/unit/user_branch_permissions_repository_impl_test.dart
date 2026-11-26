// P3-ب2: المستودع المحلي (مضيف/مستقل) بقاعدة حقيقية: بوابة user_permissions_manage،
// المنح/الإلغاء/المجموعة، نسخ فرع إلى فرع، وأثر المنح على فحص الصلاحية الفعلي
// (requirePermission بفرع الجهاز المقترن). + سلسلة مبدّل فرع الصلاحيات.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/repositories/user_branch_permissions_repository_impl.dart';
import 'package:picpos_erp/domain/models/user_branch_permissions.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

class _Auth extends AuthNotifier {
  _Auth(this._state);
  final AuthState _state;
  @override
  AuthState build() => _state;
}

void main() {
  late AppDatabase db;
  late int b1;
  late int b2;
  late int target;
  late UserBranchPermissionsRepositoryImpl admin;

  Future<int> roleId(String n) async =>
      (await db.getAllRoles()).firstWhere((r) => r.name == n).id;

  Future<int> mkUser(String name, String role) async => db.into(db.users).insert(
      UsersCompanion.insert(
          username: 'usr_$name',
          passwordHash: 'x',
          displayName: name,
          roleId: Value(await roleId(role))));

  UserBranchPermissionsRepositoryImpl repoFor(int actor) =>
      UserBranchPermissionsRepositoryImpl(db, actorId: actor, viaHost: false);

  setUp(() async {
    db = AppDatabase.forTesting();
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    target = await mkUser('t', 'كاشير');
    await db.setUserBranchAccess(target, [b1, b2]);
    admin = repoFor(1);
  });
  tearDown(() => db.close());

  test('001 بوابة user_permissions_manage: بدونها يرفض كل شيء برسالة', () async {
    final cashier = await mkUser('c', 'كاشير');
    final r = repoFor(cashier);
    await expectLater(r.load(target), throwsA(isA<UserPermissionsFailure>()));
    await expectLater(
        r.setGrant(
            userId: target,
            branchId: b1,
            code: 'pos_access',
            effect: 'deny',
            reason: 'x'),
        throwsA(isA<UserPermissionsFailure>()
            .having((e) => e.status, 'status', 403)));
    expect(
        (await db.select(db.userBranchPermissions).get()), isEmpty);
  });

  test('002 المنح والمنع والإلغاء ثم القراءة والصلاحية الفعلية', () async {
    await admin.setGrant(
        userId: target,
        branchId: b1,
        code: 'sales_delete',
        effect: 'allow',
        reason: 'مشرف');
    await admin.setGrant(
        userId: target,
        branchId: b1,
        code: 'pos_access',
        effect: 'deny',
        reason: 'إيقاف');
    var snap = await admin.load(target);
    expect(snap.grantFor(b1, 'sales_delete')!.effect, 'allow');
    expect(snap.grantFor(b1, 'pos_access')!.isDeny, isTrue);
    expect(snap.access.map((a) => a.branchId).toSet(), {b1, b2});
    final eff = await admin.effective(target, b1);
    final byCode = {for (final e in eff) e.code: e};
    expect(byCode['sales_delete']!.source, EffectiveSource.individualAllow);
    expect(byCode['pos_access']!.granted, isFalse);
    expect(byCode['pos_access']!.source, EffectiveSource.individualDeny);
    await admin.revokeGrant(
        userId: target,
        branchId: b1,
        code: 'pos_access',
        effect: 'deny',
        reason: 'انتهى');
    snap = await admin.load(target);
    expect(snap.grantFor(b1, 'pos_access'), isNull);
    // السبب إلزامي وكود وهمي مرفوض بفشل مقروء.
    await expectLater(
        admin.setGrant(
            userId: target,
            branchId: b1,
            code: 'pos_access',
            effect: 'deny',
            reason: ' '),
        throwsA(isA<UserPermissionsFailure>()
            .having((e) => e.code, 'code', 'reason_required')));
    await expectLater(
        admin.setGrant(
            userId: target,
            branchId: b1,
            code: 'fake_code',
            effect: 'deny',
            reason: 'x'),
        throwsA(isA<UserPermissionsFailure>()
            .having((e) => e.code, 'code', 'unknown_permission_code')));
  });

  test('003 مجموعة الفرع عبر المستودع تغيّر الصلاحية الفعلية', () async {
    final acct = await roleId('محاسب');
    await admin.setBranchRole(
        userId: target, branchId: b2, roleId: acct, reason: 'م');
    final snap = await admin.load(target);
    expect(snap.access.firstWhere((a) => a.branchId == b2).roleId, acct);
    expect(snap.access.firstWhere((a) => a.branchId == b1).roleId, isNull);
    final eff = await admin.effective(target, b2);
    expect(eff.any((e) => e.source == EffectiveSource.branchGroup), isTrue);
    await admin.setBranchRole(
        userId: target, branchId: b2, roleId: null, reason: 'ع');
    expect(
        (await admin.load(target))
            .access
            .firstWhere((a) => a.branchId == b2)
            .roleId,
        isNull);
  });

  test('004 نسخ فرع إلى فرع بقاعدة حقيقية ثم أثره في الفرع الهدف', () async {
    await admin.setGrant(
        userId: target,
        branchId: b1,
        code: 'sales_delete',
        effect: 'allow',
        reason: 'م');
    await admin.setGrant(
        userId: target,
        branchId: b1,
        code: 'pos_access',
        effect: 'deny',
        reason: 'م');
    expect(await db.userHasPermission(target, 'sales_delete', branchId: b2),
        isFalse);
    final report = await copyBranchGrants(admin,
        snapshot: await admin.load(target),
        fromBranchId: b1,
        toBranchId: b2,
        reason: 'نسخ');
    expect(report.copied.toSet(), {'sales_delete', 'pos_access'});
    expect(report.hasFailures, isFalse);
    expect(await db.userHasPermission(target, 'sales_delete', branchId: b2),
        isTrue);
    expect(await db.userHasPermission(target, 'pos_access', branchId: b2),
        isFalse);
    // نسخ ثانٍ ⇒ لا تغيير.
    final again = await copyBranchGrants(admin,
        snapshot: await admin.load(target),
        fromBranchId: b1,
        toBranchId: b2,
        reason: 'نسخ');
    expect(again.copied, isEmpty);
    expect(again.unchanged.length, 2);
  });

  test('005 تكامل: المنح عبر المستودع يظهر في requirePermission بفرع الجهاز',
      () async {
    Request req(int dev) => Request('GET', Uri.parse('http://x/api/x'),
        context: {
          ApiUserCtx.userIdKey: target,
          'lanDeviceBranchId': dev,
        });
    Future<bool> ok(String code, int dev) async =>
        await ApiUserCtx.requirePermission(req(dev), db, code) == null;

    expect(await ok('sales_delete', b1), isFalse);
    await admin.setGrant(
        userId: target,
        branchId: b1,
        code: 'sales_delete',
        effect: 'allow',
        reason: 'اختبار');
    expect(await ok('sales_delete', b1), isTrue);
    expect(await ok('sales_delete', b2), isFalse);
    await admin.setGrant(
        userId: target,
        branchId: 0,
        code: 'pos_access',
        effect: 'deny',
        reason: 'كل الفروع');
    expect(await ok('pos_access', b1), isFalse);
    expect(await ok('pos_access', b2), isFalse);
  });

  test('006 التصعيد الذاتي عبر المستودع المحلي مرفوض', () async {
    await expectLater(
        admin.setGrant(
            userId: 1,
            branchId: b1,
            code: 'pos_access',
            effect: 'deny',
            reason: 'x'),
        throwsA(isA<UserPermissionsFailure>()
            .having((e) => e.code, 'code', 'self_escalation')));
  });

  group('سلسلة مبدّل فرع الصلاحيات (الجلسة)', () {
    Future<ProviderContainer> make(int uid) async {
      final user = await (db.select(db.users)..where((u) => u.id.equals(uid))).getSingle();
      final role = await db.getRoleById(user.roleId!);
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        authProvider.overrideWith(() => _Auth(AuthState(
            isAuthenticated: true,
            userWithRole: UserWithRole(user: user, role: role)))),
        activeBranchIdProvider.overrideWith((ref) async => b1),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('007 التبديل يغيّر صلاحيات الواجهة فقط ولا يغيّر الفرع النشط', () async {
      await db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: target,
              permissionCode: 'pos_access',
              branchId: Value(b1),
              effect: const Value('deny')));
      final c = await make(target);
      c.listen(currentUserPermissionsProvider, (_, _) {});
      // بلا تبديل: الفرع النشط b1 ⇒ pos_access محجوب.
      expect(await c.read(currentUserPermissionsProvider.future),
          isNot(contains('pos_access')));
      c.read(permissionBranchOverrideProvider.notifier).select(b2);
      expect(await c.read(permissionBranchIdProvider.future), b2);
      expect(await c.read(currentUserPermissionsProvider.future),
          contains('pos_access'),
          reason: 'في الفرع الثاني لا deny');
      expect(await c.read(activeBranchIdProvider.future), b1,
          reason: 'الفرع النشط للمستندات لا يتغيّر');
      c.read(permissionBranchOverrideProvider.notifier).select(b1);
      expect(await c.read(currentUserPermissionsProvider.future),
          isNot(contains('pos_access')));
      c.read(permissionBranchOverrideProvider.notifier).clear();
      expect(await c.read(permissionBranchIdProvider.future), b1);
      final ov = c.read(permissionBranchOverrideProvider);
      expect(ov, isNull);
    });

    test('008 التجاوز يُنسب لصاحبه: يحمل معرّف المستخدم الحالي', () async {
      final c = await make(target);
      c.read(permissionBranchOverrideProvider.notifier).select(b2);
      expect(c.read(permissionBranchOverrideProvider)!.userId, target);
      expect(c.read(permissionBranchOverrideProvider)!.branchId, b2);
    });

    test('009 خيارات المبدّل: فروع المستخدم فقط؛ فرع واحد ⇒ قائمة من واحد',
        () async {
      var c = await make(target);
      var ids = (await c.read(permissionBranchChoicesProvider.future))
          .map((b) => b.id)
          .toSet();
      expect(ids, {b1, b2});
      await db.setUserBranchAccess(target, [b1]);
      c = await make(target);
      ids = (await c.read(permissionBranchChoicesProvider.future))
          .map((b) => b.id)
          .toSet();
      expect(ids, {b1}, reason: 'فرع واحد ⇒ المبدّل لا يظهر (أقل من 2)');
    });

    test('010 مدير النظام: كل الفروع غير المحذوفة', () async {
      final c = await make(1);
      final ids = (await c.read(permissionBranchChoicesProvider.future))
          .map((b) => b.id)
          .toSet();
      expect(ids.containsAll({b1, b2}), isTrue);
    });
  });
}
