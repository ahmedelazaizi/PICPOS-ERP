// «ت9» — منحة رموز مركز التقارير عند الترقية، على المحرّكين.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/role_grant_preflight_service.dart';

void reportCodesGrantCases({
  required Future<AppDatabase> Function() boot,
  required Future<void> Function() dispose,
}) {
  late AppDatabase db;
  late int viewer, partial, waiting, blind;

  /// الرمز ← نمط منحه.
  Future<Map<String, String>> grants(int role) async => {
        for (final r in await db.customSelect(
          'SELECT p.code, rp.grant_mode FROM role_permissions rp '
          'JOIN permissions p ON p.id = rp.permission_id WHERE rp.role_id = ?',
          variables: [Variable<int>(role)],
        ).get())
          r.read<String>('code'): r.read<String>('grant_mode'),
      };

  Future<int> role(String name, List<String> codes) async {
    final id = await db.into(db.roles).insert(
        RolesCompanion.insert(name: name, isSystemRole: const Value(false)));
    await db.setRolePermissions(id, [
      for (final p in await db.getAllPermissions())
        if (codes.contains(p.code)) p.id,
    ]);
    return id;
  }

  Future<void> individual(int user, int branch, String code, String effect) =>
      db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: user,
              branchId: Value(branch),
              permissionCode: code,
              effect: Value(effect),
              createdAt: Value(DateTime.now())));

  Future<Map<String, String>> individualOf(int user, int branch) async => {
        for (final g in await (db.select(db.userBranchPermissions)
              ..where((g) => g.userId.equals(user) & g.branchId.equals(branch)))
            .get())
          g.permissionCode: g.effect,
      };

  /// مسار الإقلاع الفعلي.
  Future<void> startup() =>
      RoleGrantPreflightService(db).grantMissingDefaultsOnce();

  setUpAll(() async {
    db = await boot();
    await db.syncAllPermissions();
    // قاعدة قبل الترقية: بلا ختم، والأدوار بما كانت تملكه.
    await db.customStatement(
        'DELETE FROM settings WHERE key = ?', [kReportCodesGrantFlag]);
    viewer = await role('مشاهد ت9', [PermissionCodes.reportsView]);
    partial = await role('جزئي ت9',
        [PermissionCodes.reportsView, PermissionCodes.reportsSales]);
    waiting = await role('مشروط ت9', [PermissionCodes.reportsView]);
    blind = await role('بلا تقارير ت9', [PermissionCodes.salesView]);
    await db.customStatement(
        "UPDATE role_permissions SET grant_mode = 'conditional' "
        'WHERE role_id = ?',
        [waiting]);
  });
  tearDownAll(() => dispose());

  test('من له reports_view يأخذ الرموز الثلاثة عشر، وغيره لا شيء', () async {
    final user = await db.createUser(
        username: 'solo_r9',
        password: 'Solo-2026-x',
        displayName: 'فردي',
        roleId: blind);
    await individual(user, 0, PermissionCodes.reportsView, 'allow');
    await individual(user, 0, PermissionCodes.reportsProfit, 'deny');
    await individual(user, 7, PermissionCodes.reportsView, 'deny');

    await startup();

    expect(kReportCodesForViewers, hasLength(13));
    for (final r in [viewer, partial]) {
      expect(await grants(r), {
        for (final c in [PermissionCodes.reportsView, ...kReportCodesForViewers])
          c: 'allow',
      });
    }
    expect((await grants(waiting)).values.toSet(), {'conditional'});
    expect(await grants(waiting), hasLength(14));
    expect((await grants(blind)).keys, [PermissionCodes.salesView]);

    final everywhere = await individualOf(user, 0);
    expect(everywhere, hasLength(14));
    expect(everywhere[PermissionCodes.reportsProfit], 'deny',
        reason: 'المنع الصريح لا يُمس');
    expect(everywhere[PermissionCodes.reportsPurchases], 'allow');
    expect(await individualOf(user, 7), hasLength(1));
  });

  test('مرة واحدة: ما ينزعه المدير بعدها يبقى منزوعاً', () async {
    await startup();
    await db.customStatement(
      'DELETE FROM role_permissions WHERE role_id = ? AND permission_id = '
      '(SELECT id FROM permissions WHERE code = ?)',
      [viewer, PermissionCodes.reportsPurchases],
    );

    await startup();
    await db.grantReportCodesToViewersOnce();

    expect(await grants(viewer), hasLength(13));
    expect((await grants(viewer)).keys,
        isNot(contains(PermissionCodes.reportsPurchases)));
    // دور يُنشأ بعد الترقية لا يأخذ إلا ما يُمنح له.
    final later = await role('لاحق ت9', [PermissionCodes.reportsView]);
    await startup();
    expect(await grants(later), hasLength(1));
  });

  test('رموز الجدولة والمشاركة والمصمم ليست لغير مدير النظام', () async {
    final rows = await db.customSelect(
      'SELECT DISTINCT r.name FROM role_permissions rp '
      'JOIN roles r ON r.id = rp.role_id '
      'JOIN permissions p ON p.id = rp.permission_id '
      'WHERE p.code IN (?, ?, ?)',
      variables: [
        for (final c in [
          PermissionCodes.reportsSchedule,
          PermissionCodes.reportsShare,
          PermissionCodes.reportsDesign,
        ])
          Variable<String>(c),
      ],
    ).get();
    expect({for (final r in rows) r.read<String>('name')},
        anyOf(isEmpty, {'مدير النظام'}));
  });
}
