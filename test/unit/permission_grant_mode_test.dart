// ص-0: `userGrantMode` / `userHasUnconditionalPermission` على قاعدةٍ حقيقية.
// عقدٌ: `userHasPermission` نفسُه لا يتغيّر (المشروطُ ممنوحٌ فيه — الواجهةُ تفتح
// الشاشة)، والبوّابةُ الصارمةُ وحدها تميّز المشروط.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/permission_grant_mode.dart';

void main() {
  late AppDatabase db;
  const code = 'sales_delete';

  Future<int> permId(String c) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == c).id;

  Future<int> roleWith(String name, String? mode) async {
    final id = await db.insertRole(name: name);
    if (mode != null) {
      final p = await permId(code);
      await db.setRolePermissions(id, [p], modes: {p: mode});
    }
    return id;
  }

  Future<int> userOf(String name, int role) => db.into(db.users).insert(
      UsersCompanion.insert(
          username: 'u_$name',
          passwordHash: 'x',
          displayName: name,
          roleId: Value(role)));

  setUp(() => db = AppDatabase.forTesting());
  tearDown(() => db.close());

  test('allow ⇒ allow، conditional ⇒ conditional، بلا صف ⇒ none', () async {
    final a = await userOf('a', await roleWith('r_allow', PermissionCodes.grantAllow));
    final c = await userOf('c', await roleWith('r_cond', PermissionCodes.grantConditional));
    final n = await userOf('n', await roleWith('r_none', null));
    expect(await db.userGrantMode(a, code), PermissionCodes.grantAllow);
    expect(await db.userGrantMode(c, code), PermissionCodes.grantConditional);
    expect(await db.userGrantMode(n, code), kGrantModeNone);
    expect(await db.userHasUnconditionalPermission(a, code), isTrue);
    expect(await db.userHasUnconditionalPermission(c, code), isFalse);
    expect(await db.userHasUnconditionalPermission(n, code), isFalse);
  });

  test('userHasPermission لا يتغيّر: المشروطُ ممنوحٌ فيه (سلوك الواجهة)', () async {
    final c = await userOf('c2', await roleWith('r_cond2', PermissionCodes.grantConditional));
    expect(await db.userHasPermission(c, code), isTrue);
  });

  test('مستخدمٌ غير موجود أو بلا دور ⇒ none', () async {
    expect(await db.userGrantMode(99999, code), kGrantModeNone);
  });

  test('مدير النظام: allow لغير الحرج؛ والحرجُ بلا صفّ ⇒ none', () async {
    expect(await db.userGrantMode(1, code), PermissionCodes.grantAllow);
    final critical = PermissionCodes.criticalFinancialOps.first;
    final pid = await permId(critical);
    await (db.delete(db.rolePermissions)
          ..where((r) => r.roleId.equals(1) & r.permissionId.equals(pid)))
        .go();
    expect(await db.userGrantMode(1, critical), kGrantModeNone);
  });
}
