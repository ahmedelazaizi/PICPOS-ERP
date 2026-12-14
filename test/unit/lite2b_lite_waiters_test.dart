// LITE-2b ف-11: قائمةُ النُّدُل في «لايت» من المستخدمين (بلا بيانات شخصية)،
// وفي الكاملة من الموظفين كما كانت. والحوارُ المجمَّد لا يُمَسّ.
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show databaseProvider, hrRepositoryProvider;
import 'package:picpos_erp/data/repositories/hr_repository_impl.dart';
import 'package:picpos_erp/data/repositories/lite_waiter_hr_repository.dart';

void main() {
  late AppDatabase db;
  late int waiterUser;
  late int inactiveWaiter;
  late int cashierUser;

  Future<int> role(String name, List<String> codes) async {
    final id =
        await db.into(db.roles).insert(RolesCompanion.insert(name: name));
    final perms = await db.getAllPermissions();
    final ids = [for (final p in perms) if (codes.contains(p.code)) p.id];
    expect(ids.length, codes.length);
    await db.setRolePermissions(id, ids);
    return id;
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    final waiterRole = await role('نادل (اختبار)', [PermissionCodes.tablesAddItems]);
    final cashierRole = await role('كاشير (اختبار)', [PermissionCodes.posSave]);
    waiterUser = await db.createUser(
        username: 'wael', password: 'Qz#L2b-Pass-1xK', displayName: 'وائل', roleId: waiterRole);
    inactiveWaiter = await db.createUser(
        username: 'gone', password: 'Qz#L2b-Pass-2xK', displayName: 'خارج', roleId: waiterRole);
    await (db.update(db.users)..where((u) => u.id.equals(inactiveWaiter)))
        .write(const UsersCompanion(isActive: Value(false)));
    cashierUser = await db.createUser(
        username: 'kas', password: 'Qz#L2b-Pass-3xK', displayName: 'كاشير', roleId: cashierRole);
    // موظفٌ بنفس الاسم وراتبٌ — في الكاملة هو المصدر؛ وفي «لايت» لا يُقرأ.
    await db.into(db.employees).insert(EmployeesCompanion.insert(
        name: 'موظف الموارد',
        role: const Value('waiter'),
        salary: const Value(777),
        phone: const Value('0790000000')));
  });
  tearDown(() => db.close());

  group('المستودعُ في «لايت»', () {
    test('المستخدمون النشطون الحاملون لـtables_add_items فقط', () async {
      final list = await LiteWaiterHrRepository(db)
          .getAllEmployees(allowedBranchIds: null);
      final ids = list.map((e) => e.id).toSet();
      expect(ids, contains(waiterUser));
      expect(ids, isNot(contains(inactiveWaiter)), reason: 'غيرُ نشط');
      expect(ids, isNot(contains(cashierUser)), reason: 'بلا الصلاحية');
      expect(list.map((e) => e.name), isNot(contains('موظف الموارد')),
          reason: 'لا يُقرأ جدولُ الموظفين في لايت');
    });

    test('الاسمُ والمعرّفُ فقط: بلا راتبٍ ولا هاتفٍ ولا فرعٍ', () async {
      final list = await LiteWaiterHrRepository(db)
          .getAllEmployees(allowedBranchIds: null);
      final w = list.firstWhere((e) => e.id == waiterUser);
      expect(w.name, 'وائل');
      expect(w.role, 'waiter');
      expect(w.salary, 0);
      expect(w.phone, isNull);
      expect(w.branchId, isNull);
      expect(w.deviceUserId, isNull);
    });

    test('المعرّفُ هو users.id: مفتاحُ table_orders.user_id الأجنبيّ', () async {
      final list = await LiteWaiterHrRepository(db)
          .getAllEmployees(allowedBranchIds: null);
      final id = list.firstWhere((e) => e.name == 'وائل').id;
      final user = await (db.select(db.users)..where((u) => u.id.equals(id)))
          .getSingle();
      expect(user.displayName, 'وائل');
    });

    test('حصرُ الفرع: المستخدمُ بلا وصولٍ للفرع المسموح لا يظهر', () async {
      final b = await db
          .into(db.branches)
          .insert(BranchesCompanion.insert(name: 'فرع اختبار'));
      await db.setUserBranchAccess(waiterUser, [b]);
      final inBranch = await LiteWaiterHrRepository(db)
          .getAllEmployees(allowedBranchIds: {b});
      expect(inBranch.map((e) => e.id), contains(waiterUser));
      final other = await LiteWaiterHrRepository(db)
          .getAllEmployees(allowedBranchIds: {b + 100});
      expect(other.map((e) => e.id), isNot(contains(waiterUser)));
    });
  });

  group('المزوِّد يختار بحسب الإصدار', () {
    ProviderContainer container() {
      final c = ProviderContainer(
          overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(c.dispose);
      return c;
    }

    tearDown(() => EffectiveEdition.debugOverride = null);

    test('لايت ⇒ المستودعُ المبنيُّ على المستخدمين', () async {
      EffectiveEdition.debugOverride = 'lite';
      final repo = container().read(hrRepositoryProvider);
      expect(repo, isA<LiteWaiterHrRepository>());
      final names = (await repo.getAllEmployees(allowedBranchIds: null))
          .map((e) => e.name);
      expect(names, contains('وائل'));
      expect(names, isNot(contains('موظف الموارد')));
    });

    test('الكاملة ⇒ الموظفون من الموارد البشرية كما كانوا', () async {
      EffectiveEdition.debugOverride = 'full';
      final repo = container().read(hrRepositoryProvider);
      expect(repo, isNot(isA<LiteWaiterHrRepository>()));
      expect(repo, isA<HRRepositoryImpl>());
      final list = await repo.getAllEmployees(allowedBranchIds: null);
      expect(list.map((e) => e.name), ['موظف الموارد']);
      expect(list.single.salary, 777, reason: 'الكاملةُ لا تتغيّر');
    });
  });

  test('الحوارُ المجمَّد لم يُعدَّل: ما زال يقرأ hrRepositoryProvider', () {
    final src = File('lib/presentation/screens/tables/table_order_dialogs.dart')
        .readAsStringSync();
    expect(src, contains('ref.read(hrRepositoryProvider)'));
    expect(src, contains('hrRepo.getAllEmployees('));
    expect(src, isNot(contains('lite_waiter')));
    expect(src, isNot(contains('EffectiveEdition')));
  });
}
