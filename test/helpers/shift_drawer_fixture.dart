// LOCK-1 — a cashier needs an assigned drawer before a shift opens. NOT a test.
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';

/// Assigns [userId] the till the test already uses, so its money lands in the
/// same safe as before the rule: [safeId], else the cash safe the sale would
/// resolve to (the user's branch, then the general one).
///
/// `mirrorCashDrawerOwner` is what a branch device writes: it takes a default
/// safe, which the manager's screen does not offer. Tests about assigning a
/// drawer use `createUserCashDrawer`. Null: a treasury manager needs none.
Future<int?> giveTill(AppDatabase db, int userId, {int? safeId}) async {
  final own = await db.userCashDrawer(userId);
  if (own != null) return own.id;
  if (await db.userHasPermission(userId, PermissionCodes.treasuryManage)) {
    return null;
  }
  await db.ensureCentralSafe();
  final branch = await db.getUserBranchId(userId);
  final central = (await db.getCentralSafe())?.id;
  final taken = await db.cashDrawerOwners();
  final tills = [
    for (final s in await db.select(db.safes).get())
      if (s.safeType == 'cash' &&
          s.isActive &&
          s.id != central &&
          !taken.containsKey(s.id))
        s,
  ];
  final till = safeId ??
      (tills.where((s) => branch != null && s.branchId == branch).firstOrNull ??
              tills.where((s) => s.isDefault).firstOrNull)
          ?.id;
  if (till == null) {
    // Every till has its cashier: a new drawer, as the manager would create.
    return db.createUserCashDrawer(userId: userId, actorUserId: 1);
  }
  await db.mirrorCashDrawerOwner(till, userId);
  return till;
}

/// For tests about the branch / general safe a shift falls back to: with an
/// assigned drawer that fallback never runs, so it now belongs to a holder of
/// `treasury_manage`, who opens a shift without one.
Future<void> letManageTreasury(AppDatabase db, int userId) async {
  final user = await (db.select(db.users)..where((u) => u.id.equals(userId)))
      .getSingle();
  final p = await (db.select(db.permissions)
        ..where((x) => x.code.equals(PermissionCodes.treasuryManage))
        ..limit(1))
      .getSingle();
  await db.addPermissionToRole(user.roleId!, p.id);
}
