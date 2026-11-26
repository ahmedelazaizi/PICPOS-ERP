// P3-ب1 (schema 201 §3-أ، المفصل 1، م-3، بند 10): صلاحيات المستخدم لكل فرع
// عبر الـDAO. مستخدم بلا صفوف = السلوك الحالي حرفياً.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/permissions_effective_report.dart';
import 'package:picpos_erp/core/permissions/role_grant_matrix.dart';
import 'package:picpos_erp/data/database/daos/permissions_effective_report_dao.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/extensions/branch_dedup_extension.dart';

void main() {
  late AppDatabase db;
  late int b1;
  late int b2;

  setUp(() async {
    db = AppDatabase.forTesting();
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
  });
  tearDown(() => db.close());

  Future<int> roleByName(String name) async =>
      (await db.getAllRoles()).firstWhere((r) => r.name == name).id;

  Future<int> mkUser(String name, int roleId) =>
      db.into(db.users).insert(UsersCompanion.insert(
          username: 'usr_$name',
          passwordHash: 'x',
          displayName: name,
          roleId: Value(roleId)));

  Future<void> grant(int user, int branch, String code, String effect,
      {DateTime? deletedAt}) async {
    await db.into(db.userBranchPermissions).insert(
        UserBranchPermissionsCompanion.insert(
            userId: user,
            permissionCode: code,
            branchId: Value(branch),
            effect: Value(effect),
            deletedAt: Value(deletedAt)));
  }

  /// الصيغة القديمة مكتوبة مستقلة عن الـDAO: من الجداول الخام مباشرة.
  Future<Set<String>> legacyCodes(int roleId) async {
    final role = await db.getRoleById(roleId);
    final rows = await db.customSelect(
      'SELECT p.code AS code FROM role_permissions rp '
      'JOIN permissions p ON p.id = rp.permission_id WHERE rp.role_id = ?',
      variables: [Variable.withInt(roleId)],
    ).get();
    final assigned = {for (final r in rows) r.data['code'] as String};
    if (role != null && role.isSystemRole && role.name == 'مدير النظام') {
      final all = {for (final p in await db.getAllPermissions()) p.code};
      return {
        'system_admin',
        ...all.where((c) =>
            !PermissionCodes.criticalFinancialOps.contains(c) ||
            assigned.contains(c)),
      };
    }
    return assigned;
  }

  Set<String> noMarkers(Iterable<String> c) =>
      c.where((e) => !e.startsWith(PermissionCodes.conditionalPrefix)).toSet();

  test('001 (أ) بلا صفوف: أكواد كل أدوار المصفوفة (≥9؛ الفعلي 11) قبل = بعد',
      () async {
    final names = RoleGrantMatrix.defaultGrants.keys.toList();
    expect(names.length, greaterThanOrEqualTo(9));
    var i = 0;
    for (final name in names) {
      final rid = await roleByName(name);
      final uid = await mkUser('u${i++}', rid);
      final expected = await legacyCodes(rid);
      final noBranch = noMarkers(await db.getUserPermissionCodes(uid));
      expect(noBranch, expected, reason: 'بلا فرع: $name');
      for (final b in [b1, b2, 999]) {
        expect(noMarkers(await db.getUserPermissionCodes(uid, branchId: b)),
            expected,
            reason: '$name فرع $b');
      }
      for (final code in {...expected, 'sales_delete', 'pos_access'}) {
        final legacy = expected.contains('system_admin') &&
                !PermissionCodes.criticalFinancialOps.contains(code)
            ? true
            : expected.contains(code);
        expect(await db.userHasPermission(uid, code), legacy,
            reason: '$name/$code بلا فرع');
        expect(await db.userHasPermission(uid, code, branchId: b1), legacy,
            reason: '$name/$code فرع');
      }
    }
  });

  test('002 (ب) deny لكود في B1: يُرفض في B1 ويُقبل في B2 وبلا فرع', () async {
    final uid = await mkUser('c1', await roleByName('كاشير'));
    expect(await db.userHasPermission(uid, 'pos_access'), isTrue);
    await grant(uid, b1, 'pos_access', 'deny');
    expect(await db.userHasPermission(uid, 'pos_access', branchId: b1), isFalse);
    expect(await db.userHasPermission(uid, 'pos_access', branchId: b2), isTrue);
    expect(await db.userHasPermission(uid, 'pos_access'), isTrue);
    expect(await db.getUserPermissionCodes(uid, branchId: b1),
        isNot(contains('pos_access')));
    expect(await db.getUserPermissionCodes(uid, branchId: b2),
        contains('pos_access'));
  });

  test('003 (ج) allow لكود لا تمنحه المجموعة: يُقبل في B1 ويُرفض في B2', () async {
    final uid = await mkUser('c2', await roleByName('كاشير'));
    expect(await db.userHasPermission(uid, 'sales_delete'), isFalse);
    await grant(uid, b1, 'sales_delete', 'allow');
    expect(await db.userHasPermission(uid, 'sales_delete', branchId: b1), isTrue);
    expect(await db.userHasPermission(uid, 'sales_delete', branchId: b2), isFalse);
    expect(await db.userHasPermission(uid, 'sales_delete'), isFalse);
  });

  test('004 صف branch_id=0 يسري في كل الفروع وبلا فرع', () async {
    final uid = await mkUser('c3', await roleByName('كاشير'));
    await grant(uid, 0, 'sales_delete', 'allow');
    await grant(uid, 0, 'pos_access', 'deny');
    for (final b in <int?>[b1, b2, null]) {
      expect(await db.userHasPermission(uid, 'sales_delete', branchId: b), isTrue);
      expect(await db.userHasPermission(uid, 'pos_access', branchId: b), isFalse);
    }
  });

  test('005 المنع يغلب المنح عبر الـDAO (allow فرع + deny عام)', () async {
    final uid = await mkUser('c4', await roleByName('كاشير'));
    await grant(uid, b1, 'sales_delete', 'allow');
    await grant(uid, 0, 'sales_delete', 'deny');
    expect(await db.userHasPermission(uid, 'sales_delete', branchId: b1), isFalse);
  });

  test('006 الصف المحذوف (deleted_at) لا يُحتسب', () async {
    final uid = await mkUser('c5', await roleByName('كاشير'));
    await grant(uid, b1, 'pos_access', 'deny', deletedAt: DateTime.now());
    await grant(uid, b1, 'sales_delete', 'allow', deletedAt: DateTime.now());
    expect(await db.userHasPermission(uid, 'pos_access', branchId: b1), isTrue);
    expect(await db.userHasPermission(uid, 'sales_delete', branchId: b1), isFalse);
  });

  test('007 مجموعة الفرع (user_branch_access.role_id) تحل محل العامة في فرعها',
      () async {
    final cashier = await roleByName('كاشير');
    final manager = await roleByName('مدير فرع');
    final uid = await mkUser('c6', cashier);
    await db.setUserBranchAccess(uid, [b1, b2]);
    await (db.update(db.userBranchAccess)
          ..where((a) => a.userId.equals(uid) & a.branchId.equals(b1)))
        .write(UserBranchAccessCompanion(roleId: Value(manager)));
    final managerCodes = noMarkers(await legacyCodes(manager));
    final cashierCodes = noMarkers(await legacyCodes(cashier));
    expect(noMarkers(await db.getUserPermissionCodes(uid, branchId: b1)),
        managerCodes);
    expect(noMarkers(await db.getUserPermissionCodes(uid, branchId: b2)),
        cashierCodes);
    expect(noMarkers(await db.getUserPermissionCodes(uid)), cashierCodes);
    expect(managerCodes, isNot(cashierCodes));
    final extra = managerCodes.difference(cashierCodes).first;
    expect(await db.userHasPermission(uid, extra, branchId: b1), isTrue);
    expect(await db.userHasPermission(uid, extra, branchId: b2), isFalse);
  });

  test('008 (و) العمليات الحرجة تبقى بصف صريح حتى لمدير النظام', () async {
    final crit = PermissionCodes.criticalFinancialOps.first;
    final adminRole = await roleByName('مدير النظام');
    final base = await db.roleHasPermission(adminRole, crit);
    expect(await db.userHasPermission(1, crit), base);
    expect(await db.userHasPermission(1, crit, branchId: b1), base);
    // أي كود غير حرج: مدير النظام يملكه، و deny في B1 يحجبه في B1 فقط.
    expect(await db.userHasPermission(1, 'pos_access', branchId: b1), isTrue);
    await grant(1, b1, 'pos_access', 'deny');
    expect(await db.userHasPermission(1, 'pos_access', branchId: b1), isFalse);
    expect(await db.userHasPermission(1, 'pos_access', branchId: b2), isTrue);
    expect(await db.getUserPermissionCodes(1, branchId: b1),
        contains('system_admin'));
    // الحرج: بلا صف صريح لا يُمنح، وبصف allow صريح في B1 يُمنح في B1 فقط.
    if (!base) {
      await grant(1, b1, crit, 'allow');
      expect(await db.userHasPermission(1, crit, branchId: b1), isTrue);
      expect(await db.userHasPermission(1, crit, branchId: b2), isFalse);
      expect(await db.getUserPermissionCodes(1, branchId: b2),
          isNot(contains(crit)));
    }
    // الحرج لا يظهر في أكواد مدير النظام بلا إسناد صريح.
    final base2 = await db.getUserPermissionCodes(1, branchId: b2);
    expect(base2.contains(crit), base);
  });

  test('009 (ز) م-3: المدير المالي بفرع واحد لا يرى غيره، ومدير النظام يرى الكل',
      () async {
    final fm = await mkUser('fm', await roleByName('مدير مالي'));
    await db.setUserBranchAccess(fm, [b1]);
    expect(await db.isFullBranchAccessUser(fm), isFalse);
    expect(await db.getUserAccessibleBranchIds(fm), [b1]);

    final adminRoleUser = await mkUser('adm2', await roleByName('مدير النظام'));
    expect(await db.isFullBranchAccessUser(adminRoleUser), isTrue);
    expect(await db.getUserAccessibleBranchIds(adminRoleUser), isEmpty);
    expect(await db.isFullBranchAccessUser(1), isTrue);
    expect(await db.getUserAccessibleBranchIds(1), isEmpty);
  });

  test('010 م-3: مدير مالي بلا صفوف فروع يُغلق (لا يُعامل كمدير نظام)', () async {
    final fm = await mkUser('fm2', await roleByName('مدير مالي'));
    expect(await db.isFullBranchAccessUser(fm), isFalse);
    expect(await db.getUserAccessibleBranchIds(fm), isEmpty);
  });

  test('011 م-3: المدير المالي لا يفقد مخازنه (م-3 للفروع فقط)', () async {
    final fm = await mkUser('fm3', await roleByName('مدير مالي'));
    expect(await db.getWarehouseScopeForUser(fm), isNull);
  });

  test('012 ترحيل م-3 على قاعدة قائمة: يربط المدير المالي بفروعه ويكتب العلم',
      () async {
    final fm = await mkUser('fm4', await roleByName('مدير مالي'));
    await db.setSetting('v201_finance_manager_branch_link_done', 'false');
    await db.linkFinanceManagersToBranches();
    final ids = await db.getUserAccessibleBranchIds(fm);
    expect(ids.toSet().containsAll({b1, b2}), isTrue,
        reason: 'لا يفقد المدير المالي فرعاً قائماً بعد حذف التجاوز');
    expect(await db.getSettingValue('v201_finance_manager_branch_link_done'),
        'true');
  });

  test('013 تقرير الصلاحية الفعلية لـ(مستخدم، فرع) مع السبب', () async {
    final cashier = await roleByName('كاشير');
    final manager = await roleByName('مدير فرع');
    final uid = await mkUser('c7', cashier);
    await db.setUserBranchAccess(uid, [b1]);
    await (db.update(db.userBranchAccess)
          ..where((a) => a.userId.equals(uid) & a.branchId.equals(b1)))
        .write(UserBranchAccessCompanion(roleId: Value(manager)));
    await grant(uid, b1, 'pos_access', 'deny');
    await grant(uid, 0, 'sales_delete', 'allow');
    final report = await db.getEffectivePermissionReport(uid, b1);
    EffectivePermissionEntry e(String c) => report.firstWhere((x) => x.code == c);
    expect(e('pos_access').granted, isFalse);
    expect(e('pos_access').source, PermissionSource.individualDeny);
    expect(e('sales_delete').source, PermissionSource.individualAllow);
    final mgrOnly = (await legacyCodes(manager))
        .difference({'pos_access', 'sales_delete'})
        .firstWhere((c) => !c.startsWith('cond:'));
    expect(e(mgrOnly).source, PermissionSource.branchGroup);
    // التقرير لا يُنتج غير ما يعيده getUserPermissionCodes.
    final granted = {for (final x in report) if (x.granted) x.code};
    expect(granted, noMarkers(await db.getUserPermissionCodes(uid, branchId: b1)));
  });

  test('014 تقرير مستخدم بلا صفوف: كل أكواده من المجموعة العامة', () async {
    final uid = await mkUser('c8', await roleByName('كاشير'));
    final report = await db.getEffectivePermissionReport(uid, b1);
    expect(report.every((x) => x.granted), isTrue);
    expect(report.every((x) => x.source == PermissionSource.userGroup), isTrue);
    expect({for (final x in report) x.code}, await legacyCodes(await roleByName('كاشير')));
  });

  // ── بند 9: الفرع المحذوف/المدموج ──────────────────────────────────────

  Future<List<UserBranchPermission>> ubpRows(int branch) =>
      (db.select(db.userBranchPermissions)
            ..where((g) => g.branchId.equals(branch)))
          .get();

  test('015 (ح) حذف الفرع يُلغي deleted_at صفوف منحه وينسخ role_id للوجهة',
      () async {
    final manager = await roleByName('مدير فرع');
    final uid = await mkUser('c9', await roleByName('كاشير'));
    await db.setUserBranchAccess(uid, [b1]);
    await (db.update(db.userBranchAccess)
          ..where((a) => a.userId.equals(uid)))
        .write(UserBranchAccessCompanion(roleId: Value(manager)));
    await grant(uid, b1, 'pos_access', 'deny');
    await grant(uid, b2, 'sales_delete', 'allow');
    await grant(uid, 0, 'sales_view', 'allow');

    await db.deleteBranch(b1, reassignUsersToBranchId: b2);

    final gone = await ubpRows(b1);
    expect(gone, hasLength(1));
    expect(gone.single.deletedAt, isNotNull);
    expect((await ubpRows(b2)).single.deletedAt, isNull,
        reason: 'صف الفرع الآخر لا يُمس');
    expect((await ubpRows(0)).single.deletedAt, isNull,
        reason: 'صف كل الفروع لا يُمس');
    final access = await (db.select(db.userBranchAccess)
          ..where((a) => a.userId.equals(uid) & a.branchId.equals(b2)))
        .getSingle();
    expect(access.roleId, manager, reason: 'المجموعة تُحمل مع النقل');
  });

  test('016 (ح) دمج الفروع المكررة: ينقل منح المدموج ويُبقي deny ويحمل role_id',
      () async {
    final manager = await roleByName('مدير فرع');
    final dupA = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع مكرر', globalId: const Value('gid-dup-canon')));
    final dupB =
        await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع مكرر'));
    final u1 = await mkUser('m1', await roleByName('كاشير'));
    final u2 = await mkUser('m2', await roleByName('كاشير'));
    await db.setUserBranchAccess(u1, [dupB]);
    await (db.update(db.userBranchAccess)..where((a) => a.userId.equals(u1)))
        .write(UserBranchAccessCompanion(roleId: Value(manager)));
    await grant(u1, dupB, 'pos_access', 'deny');
    await grant(u2, dupB, 'sales_delete', 'allow'); // بلا مقابل في الباقي
    await grant(u2, dupA, 'sales_view', 'allow');
    await grant(u2, dupB, 'sales_view', 'deny'); // تعارض: deny يغلب
    final result = await db.repairDuplicateBranches();
    expect(result.merged, hasLength(1));
    final canon = result.merged.single.canonicalId;
    final dup = result.merged.single.dupId;
    expect({canon, dup}, {dupA, dupB});

    final canonRows = (await ubpRows(canon)).where((g) => g.deletedAt == null);
    String? effectOf(int u, String code) => canonRows
        .where((g) => g.userId == u && g.permissionCode == code)
        .map((g) => g.effect)
        .singleOrNull;
    expect(effectOf(u1, 'pos_access'), 'deny');
    expect(effectOf(u2, 'sales_delete'), 'allow');
    expect(effectOf(u2, 'sales_view'), 'deny');
    expect((await ubpRows(dup)).where((g) => g.deletedAt == null), isEmpty);
    final a = await (db.select(db.userBranchAccess)
          ..where((x) => x.userId.equals(u1) & x.branchId.equals(canon)))
        .getSingle();
    expect(a.roleId, manager);
  });

  test('017 (ح) mergeDuplicateBranches (الامتداد) ينقل المنح وينسخ role_id',
      () async {
    final manager = await roleByName('مدير فرع');
    final keep = await db.into(db.branches).insert(BranchesCompanion.insert(
        name: 'فرع س', globalId: const Value('gid-keep-x')));
    final drop =
        await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع س'));
    final u = await mkUser('m3', await roleByName('كاشير'));
    await db.setUserBranchAccess(u, [drop]);
    await (db.update(db.userBranchAccess)..where((a) => a.userId.equals(u)))
        .write(UserBranchAccessCompanion(roleId: Value(manager)));
    await grant(u, drop, 'sales_delete', 'allow');

    expect(await db.mergeDuplicateBranches(), 1);

    final moved = (await ubpRows(keep)).where((g) => g.deletedAt == null);
    expect(moved.map((g) => g.permissionCode), ['sales_delete']);
    expect((await ubpRows(drop)).where((g) => g.deletedAt == null), isEmpty);
    final a = await (db.select(db.userBranchAccess)
          ..where((x) => x.userId.equals(u) & x.branchId.equals(keep)))
        .getSingle();
    expect(a.roleId, manager);
  });
}
