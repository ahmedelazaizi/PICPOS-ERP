// P3-ب1 (schema 201 §أ-12): المفصل 3 (currentUserPermissionsProvider يراقب
// الفرع النشط) وبند 8 (PermissionSyncBridge يعيد التحميل عند وصول
// user_branch_access وuser_branch_permissions).


import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/services/permission_sync_bridge.dart';
import 'package:picpos_erp/services/sync_event_bus.dart';

class _Auth extends AuthNotifier {
  _Auth(this._state);
  final AuthState _state;
  @override
  AuthState build() => _state;
}

class _Branch extends Notifier<int?> {
  @override
  int? build() => null;
  void set(int? v) => state = v;
}

final _branchProvider = NotifierProvider<_Branch, int?>(_Branch.new);

void main() {
  late AppDatabase db;
  late int b1;
  late int b2;
  late int uid;

  setUp(() async {
    db = AppDatabase.forTesting();
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    final role = (await db.getAllRoles()).firstWhere((r) => r.name == 'كاشير');
    uid = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'usr_prov',
        passwordHash: 'x',
        displayName: 'p',
        roleId: Value(role.id)));
    await db.into(db.userBranchPermissions).insert(
        UserBranchPermissionsCompanion.insert(
            userId: uid,
            permissionCode: 'pos_access',
            branchId: Value(b1),
            effect: const Value('deny')));
  });
  tearDown(() => db.close());

  Future<ProviderContainer> make() async {
    final user = await (db.select(db.users)..where((u) => u.id.equals(uid))).getSingle();
    final role = await db.getRoleById(user.roleId!);
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _Auth(AuthState(
          isAuthenticated: true,
          userWithRole: UserWithRole(user: user, role: role)))),
      activeBranchIdProvider.overrideWith((ref) async => ref.watch(_branchProvider)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('001 المفصل 3: المزوّد يراقب الفرع النشط ويُبطَل عند تبديله', () async {
    final c = await make();
    c.listen(currentUserPermissionsProvider, (_, _) {});
    // بلا فرع نشط: المجموعة العامة (deny فرع B1 لا يسري).
    expect(await c.read(currentUserPermissionsProvider.future), contains('pos_access'));
    c.read(_branchProvider.notifier).set(b1);
    expect(await c.read(currentUserPermissionsProvider.future),
        isNot(contains('pos_access')));
    c.read(_branchProvider.notifier).set(b2);
    expect(await c.read(currentUserPermissionsProvider.future),
        contains('pos_access'));
    c.read(_branchProvider.notifier).set(b1);
    expect(await c.read(currentUserPermissionsProvider.future),
        isNot(contains('pos_access')));
  });

  test('002 المزوّد بلا صفوف لا يتغير بتبديل الفرع (مستخدم 1)', () async {
    final admin = await (db.select(db.users)..where((u) => u.id.equals(1))).getSingle();
    final role = await db.getRoleById(admin.roleId!);
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      authProvider.overrideWith(() => _Auth(AuthState(
          isAuthenticated: true,
          userWithRole: UserWithRole(user: admin, role: role)))),
      activeBranchIdProvider.overrideWith((ref) async => ref.watch(_branchProvider)),
    ]);
    addTearDown(c.dispose);
    c.listen(currentUserPermissionsProvider, (_, _) {});
    final base = (await c.read(currentUserPermissionsProvider.future)).toSet();
    c.read(_branchProvider.notifier).set(b1);
    expect((await c.read(currentUserPermissionsProvider.future)).toSet(), base);
    expect(base, contains('system_admin'));
  });

  group('PermissionSyncBridge (بند 8)', () {
    Future<int> countRebuilds(String table) async {
      var builds = 0;
      final c = ProviderContainer(overrides: [
        currentUserPermissionsProvider.overrideWith((ref) async {
          builds++;
          return <String>[];
        }),
      ]);
      addTearDown(c.dispose);
      c.read(permissionSyncBridgeProvider);
      c.listen(currentUserPermissionsProvider, (_, _) {});
      await c.read(currentUserPermissionsProvider.future);
      final before = builds;
      SyncEventBus.instance.emit(SyncTablePulled(table, 1));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await c.read(currentUserPermissionsProvider.future);
      return builds - before;
    }

    test('003 user_branch_access يُبطل الصلاحيات', () async {
      expect(await countRebuilds('user_branch_access'), 1);
    });

    test('004 user_branch_permissions يُبطل الصلاحيات', () async {
      expect(await countRebuilds('user_branch_permissions'), 1);
    });

    test('005 الأربعة القديمة ما زالت تُبطل، وجدول غير ذي صلة لا يُبطل', () async {
      for (final t in ['role_permissions', 'users', 'permissions', 'roles']) {
        expect(await countRebuilds(t), 1, reason: t);
      }
      expect(await countRebuilds('products'), 0);
    });
  });
}
