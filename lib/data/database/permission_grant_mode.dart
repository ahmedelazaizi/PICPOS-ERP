// ص-0: نمطُ المنح الفعليّ لـ(مستخدم، كود، فرع) — `allow` أم `conditional` أم لا شيء.
//
// `userHasPermission` يبقى كما هو (وجودُ الصفّ = ممنوح) لأنّ الواجهةَ تفتح
// الشاشةَ للمشروط وتطلب الموافقةَ عند الفعل. أمّا **بوّابةُ الإجراء على
// الخادم** فلا يجوز أن تعدّ المشروطَ ممنوحاً بلا موافقة، فتستعمل
// [PermissionGrantMode.userHasUnconditionalPermission].
//
// القواعد (تطابق ما تحسبه `getUserPermissionCodes` من علامات `cond:`):
//  * غير ممنوح بـ`userHasPermission` ⇒ `none`.
//  * منحٌ فرديٌّ صريحٌ `allow` (لـ(U,B) أو (U,0)) ⇒ `allow`؛ هو رفعٌ مقصودٌ للشرط.
//  * مدير النظام على غير الحرج ⇒ `allow` (التجاوزُ كما كان).
//  * وإلّا يُقرأ `grant_mode` من صفّ **الدور الفعليّ** (مجموعة الفرع إن سرت
//    وإلا الدور العام) كما في `BranchPermissionInputs.effectiveRoleId`.
//    ومن ذلك مديرُ النظام على كودٍ حرجٍ بصفٍّ مشروط ⇒ `conditional`.
//  * بلا دورٍ فعليّ (`role_id` فارغ أو صفر) ⇒ `none`: «بلا دور = بلا
//    صلاحيات». لا يُبلَغ هذا السطرُ اليوم إلّا إن تغيّر الفحصُ السابق، فهو
//    يُغلَق مغلقاً لا مفتوحاً.

import '../../core/permissions/permission_codes.dart';
import '../../core/permissions/permissions_branch_resolver.dart';
import 'database.dart';

/// لا منحَ (قيمةٌ ثالثة بجانب `PermissionCodes.grantAllow/grantConditional`).
const String kGrantModeNone = 'none';

extension PermissionGrantMode on AppDatabase {
  Future<String> userGrantMode(
    int userId,
    String permissionCode, {
    int? branchId,
  }) async {
    if (!await userHasPermission(userId, permissionCode, branchId: branchId)) {
      return kGrantModeNone;
    }
    final user =
        await (select(users)..where((u) => u.id.equals(userId))).getSingleOrNull();
    if (user == null) return kGrantModeNone;

    final isCritical =
        PermissionCodes.criticalFinancialOps.contains(permissionCode);
    int? roleId;
    final inputs = await loadBranchPermissionInputs(user, branchId);
    if (inputs != null) {
      final explicitAllow = PermissionsBranchResolver.applicableGrants(
        userId: userId,
        grants: inputs.grants,
        branchId: branchId,
      ).any((g) =>
          g.code == permissionCode && g.effect == BranchGrant.allowEffect);
      if (explicitAllow) return PermissionCodes.grantAllow;
      final group = PermissionsBranchResolver.effectiveGroup(
        userGroup: inputs.userGroup,
        branchGroup: inputs.branchGroup,
        branchId: branchId,
      );
      if (group.isSystemAdmin && !isCritical) return PermissionCodes.grantAllow;
      roleId = inputs.effectiveRoleId(branchId);
    } else {
      roleId = user.roleId;
      final role = roleId == null ? null : await getRoleById(roleId);
      if (role != null &&
          role.isSystemRole &&
          role.name == 'مدير النظام' &&
          !isCritical) {
        return PermissionCodes.grantAllow;
      }
    }
    if (roleId == null || roleId == 0) return kGrantModeNone;

    final perm = await (select(permissions)
          ..where((p) => p.code.equals(permissionCode)))
        .getSingleOrNull();
    if (perm == null) return kGrantModeNone;
    final mode = (await getRolePermissionModes(roleId))[perm.id];
    return mode == PermissionCodes.grantConditional
        ? PermissionCodes.grantConditional
        : PermissionCodes.grantAllow;
  }

  /// بوّابةُ الإجراء: ممنوحٌ **بلا شرط** (المشروطُ لا يُحتسب).
  Future<bool> userHasUnconditionalPermission(
    int userId,
    String permissionCode, {
    int? branchId,
  }) async =>
      await userGrantMode(userId, permissionCode, branchId: branchId) ==
      PermissionCodes.grantAllow;
}
