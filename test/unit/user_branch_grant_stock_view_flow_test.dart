// بلاغ «منح فردي لا يتحدث»: مدير النظام يمنح `stock_view` فردياً لمستخدم
// دوره «موظف مخزن» في الفرع الرئيسي عبر مسار الشاشة نفسه (المستودع المحلي).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/repositories/user_branch_permissions_repository_impl.dart';
import 'package:picpos_erp/domain/models/user_branch_permissions.dart';
import 'package:picpos_erp/services/user_branch_permissions_service.dart';

void main() {
  late AppDatabase db;
  late int main1;
  late int target;
  late UserBranchPermissionsRepositoryImpl admin;

  setUp(() async {
    db = AppDatabase.forTesting();
    main1 = await db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: 'الفرع الرئيسي'));
    final role = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'موظف مخزن', isSystemRole: const Value(true)));
    target = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'mahmoud',
        passwordHash: 'x',
        displayName: 'mahmoud',
        roleId: Value(role)));
    await db.setUserBranchAccess(target, [main1]);
    admin = UserBranchPermissionsRepositoryImpl(db, actorId: 1, viaHost: false);
  });
  tearDown(() => db.close());

  test('stock_view معرَّف في knownCodes', () {
    expect(UserBranchPermissionsService.knownCodes,
        contains(PermissionCodes.stockView));
  });

  test('منح stock_view: يُكتب الصف ويُقرأ ويصير فعلياً ويُسجَّل التدقيق',
      () async {
    await admin.setGrant(
        userId: target,
        branchId: main1,
        code: PermissionCodes.stockView,
        effect: 'allow',
        reason: 'موظف مخزني جديد');
    final snap = await admin.load(target);
    expect(snap.grantFor(main1, PermissionCodes.stockView)?.effect, 'allow');
    final eff = await admin.effective(target, main1);
    final e = eff.firstWhere((x) => x.code == PermissionCodes.stockView);
    expect(e.granted, isTrue);
    expect(e.source, EffectiveSource.individualAllow);
    expect(
        await db.userHasPermission(target, PermissionCodes.stockView,
            branchId: main1),
        isTrue);
    final logs = await db.select(db.fieldAuditLogs).get();
    expect(logs, hasLength(1));
    expect(logs.single.changedBy, 1);
    expect(logs.single.changeReason, 'موظف مخزني جديد');
    expect(logs.single.newValue, 'allow');
  });
}
