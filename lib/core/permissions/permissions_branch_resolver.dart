// المحلِّل النقي للصلاحية الفعلية لكل فرع (schema 201، §3-أ.3 والملحق أ-12).
//
// دالة نقية: لا جدول ولا Drift ولا I/O. الـDAO يحمّل المجموعات وصفوف المنح
// الفردية ثم يستدعيها؛ فكل قاعدة هنا تُختبر بلا قاعدة بيانات.
//
// القاعدة (§3-أ.3):
//  * الأساس = أكواد مجموعة الفرع (`user_branch_access.role_id` للفرع المطلوب)
//    وإلا المجموعة العامة (`users.role_id`).
//  * + كل `allow` لـ(U,B) ولـ(U,0)، − كل `deny` لهما. **المنع يغلب المنح**.
//  * بلا فرع (`branchId == null`): المجموعة العامة + صفوف `branch_id = 0` فقط.
//  * مدير النظام (المجموعة الفعلية): كل الصلاحيات ما عدا العمليات المالية
//    الحرجة [criticalCodes] التي تبقى بصف صريح، كما في
//    `PermissionsDao.userHasPermission` اليوم (لا تُغيَّر دلالتها).
//  * بلا صفوف منح ولا مجموعة فرع ⇒ النتيجة هي نفسها السلوك السابق حرفياً.

import 'permission_codes.dart';

/// مجموعة (دور) كما يراها المحلِّل: أكواد `role_permissions` + هل هي مدير النظام.
class PermissionGroup {
  const PermissionGroup({required this.codes, this.isSystemAdmin = false});

  /// أكواد `role_permissions` للمجموعة (المسندة صراحةً).
  final Set<String> codes;

  /// الدور `مدير النظام` (نظامي): كل الأكواد غير الحرجة تلقائياً.
  final bool isSystemAdmin;
}

/// صف منح فردي (مرآة `user_branch_permissions`) بلا أي اعتماد على Drift.
class BranchGrant {
  const BranchGrant({
    required this.userId,
    required this.branchId,
    required this.code,
    required this.effect,
    this.deleted = false,
  });

  final int userId;

  /// `0` = كل الفروع.
  final int branchId;
  final String code;

  /// [allowEffect] أو [denyEffect]؛ غيرهما يُتجاهل.
  final String effect;

  /// `deleted_at != null`: الصف لا يُحتسب.
  final bool deleted;

  static const String allowEffect = 'allow';
  static const String denyEffect = 'deny';
}

/// مدخلات المحلِّل كما يحمّلها الـDAO لـ(مستخدم، فرع). `null` من الـDAO
/// يعني «لا صفوف ولا مجموعة فرع» ⇒ يُنفَّذ المسار السابق حرفياً.
class BranchPermissionInputs {
  const BranchPermissionInputs({
    required this.userGroup,
    required this.userRoleId,
    this.branchGroup,
    this.branchRoleId,
    this.grants = const [],
  });

  final PermissionGroup userGroup;
  final int? userRoleId;
  final PermissionGroup? branchGroup;
  final int? branchRoleId;
  final List<BranchGrant> grants;

  /// الدور الفعلي لعلامات `cond:` (مجموعة الفرع إن سرت وإلا العامة).
  int? effectiveRoleId(int? branchId) =>
      (branchId != null && branchGroup != null) ? branchRoleId : userRoleId;

  /// SEC-1 (ن-18): «بلا دور = بلا صلاحيات». صفوفُ المنح الفرديّة تُضاف **فوق**
  /// دور ولا تقوم مقامه: بلا دورٍ فعليّ (لا مجموعةَ فرعٍ سارية ولا دور عام)
  /// لا يملك المستخدمُ شيئاً، ولو حمل صفَّ منحٍ فرديّ.
  bool hasEffectiveRole(int? branchId) {
    final roleId = effectiveRoleId(branchId);
    return roleId != null && roleId != 0;
  }
}

/// علامة تجاوز مدير النظام في قائمة أكواد المستخدم (كما في الـDAO اليوم).
const String kSystemAdminMarker = 'system_admin';

class PermissionsBranchResolver {
  PermissionsBranchResolver._();

  /// المنح التي تسري على (U, branchId): صفوف الفرع المطلوب وصفوف `0`.
  /// بلا فرع: صفوف `0` فقط.
  static List<BranchGrant> applicableGrants({
    required int userId,
    required Iterable<BranchGrant> grants,
    int? branchId,
  }) {
    return grants.where((g) {
      if (g.deleted || g.userId != userId) return false;
      if (g.effect != BranchGrant.allowEffect &&
          g.effect != BranchGrant.denyEffect) {
        return false;
      }
      return g.branchId == 0 || (branchId != null && g.branchId == branchId);
    }).toList();
  }

  /// المجموعة الفعلية: مجموعة الفرع إن وُجدت وكان الفرع مطلوباً، وإلا العامة.
  static PermissionGroup effectiveGroup({
    required PermissionGroup userGroup,
    PermissionGroup? branchGroup,
    int? branchId,
  }) {
    if (branchId != null && branchGroup != null) return branchGroup;
    return userGroup;
  }

  /// هل [code] ممنوح؟ (المفصل 1: `userHasPermission`).
  static bool isGranted({
    required int userId,
    required String code,
    required PermissionGroup userGroup,
    PermissionGroup? branchGroup,
    Iterable<BranchGrant> grants = const [],
    int? branchId,
  }) {
    final mine = applicableGrants(
      userId: userId,
      grants: grants,
      branchId: branchId,
    ).where((g) => g.code == code).toList();
    // المنع يغلب المنح، ويغلب مدير النظام.
    if (mine.any((g) => g.effect == BranchGrant.denyEffect)) return false;
    if (mine.any((g) => g.effect == BranchGrant.allowEffect)) return true;
    final group = effectiveGroup(
      userGroup: userGroup,
      branchGroup: branchGroup,
      branchId: branchId,
    );
    if (group.isSystemAdmin &&
        !PermissionCodes.criticalFinancialOps.contains(code)) {
      return true;
    }
    return group.codes.contains(code);
  }

  /// مجموعة الأكواد الفعلية. [allCodes] لازمة لمدير النظام فقط (كل أكواد
  /// جدول `permissions`). لمدير النظام تُضاف العلامة [kSystemAdminMarker].
  static Set<String> effectiveCodes({
    required int userId,
    required PermissionGroup userGroup,
    PermissionGroup? branchGroup,
    Iterable<BranchGrant> grants = const [],
    int? branchId,
    Iterable<String> allCodes = const [],
  }) {
    final group = effectiveGroup(
      userGroup: userGroup,
      branchGroup: branchGroup,
      branchId: branchId,
    );
    final result = <String>{...group.codes};
    if (group.isSystemAdmin) {
      result.add(kSystemAdminMarker);
      result.addAll(
        allCodes.where((c) => !PermissionCodes.criticalFinancialOps.contains(c)),
      );
    }
    final mine = applicableGrants(
      userId: userId,
      grants: grants,
      branchId: branchId,
    );
    for (final g in mine) {
      if (g.effect == BranchGrant.allowEffect) result.add(g.code);
    }
    for (final g in mine) {
      if (g.effect == BranchGrant.denyEffect) result.remove(g.code);
    }
    return result;
  }
}
