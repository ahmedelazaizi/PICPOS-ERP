// تقرير «الصلاحية الفعلية» لـ(مستخدم، فرع) مع سبب كل كود (schema 201، §3-أ،
// الملحق أ-12). دالة نقية بلا واجهة؛ تُستعمل لاحقاً في P3-ب2.

import 'permission_codes.dart';
import 'permissions_branch_resolver.dart';

/// سبب ظهور كود في التقرير.
enum PermissionSource {
  /// ممنوح من المجموعة العامة (`users.role_id`).
  userGroup,

  /// ممنوح من مجموعة الفرع (`user_branch_access.role_id`).
  branchGroup,

  /// ممنوح لأن الدور مدير النظام (كل الأكواد غير الحرجة).
  systemAdmin,

  /// ممنوح بـ`allow` فردي لا تمنحه المجموعة.
  individualAllow,

  /// محجوب بـ`deny` فردي (كان سيُمنح من المجموعة أو من `allow`).
  individualDeny,
}

class EffectivePermissionEntry {
  const EffectivePermissionEntry({
    required this.code,
    required this.granted,
    required this.source,
  });

  final String code;
  final bool granted;
  final PermissionSource source;

  @override
  String toString() => '$code ${granted ? "✔" : "✘"} ($source)';
}

class EffectivePermissionReport {
  EffectivePermissionReport._();

  /// يعيد مدخلاً لكل كود ممنوح أو محجوب بـ`deny` صراحةً، مرتَّباً بالكود.
  /// [allCodes] تُستعمل لمدير النظام فقط.
  static List<EffectivePermissionEntry> build({
    required int userId,
    required PermissionGroup userGroup,
    PermissionGroup? branchGroup,
    Iterable<BranchGrant> grants = const [],
    int? branchId,
    Iterable<String> allCodes = const [],
  }) {
    final group = PermissionsBranchResolver.effectiveGroup(
      userGroup: userGroup,
      branchGroup: branchGroup,
      branchId: branchId,
    );
    final usesBranchGroup = identical(group, branchGroup);
    final mine = PermissionsBranchResolver.applicableGrants(
      userId: userId,
      grants: grants,
      branchId: branchId,
    );
    final denied = {
      for (final g in mine)
        if (g.effect == BranchGrant.denyEffect) g.code,
    };
    final effective = PermissionsBranchResolver.effectiveCodes(
      userId: userId,
      userGroup: userGroup,
      branchGroup: branchGroup,
      grants: grants,
      branchId: branchId,
      allCodes: allCodes,
    );

    PermissionSource baseSource(String code) {
      if (group.codes.contains(code)) {
        return usesBranchGroup
            ? PermissionSource.branchGroup
            : PermissionSource.userGroup;
      }
      if (group.isSystemAdmin &&
          !PermissionCodes.criticalFinancialOps.contains(code)) {
        return PermissionSource.systemAdmin;
      }
      return PermissionSource.individualAllow;
    }

    final entries = <String, EffectivePermissionEntry>{};
    for (final code in effective) {
      if (code == kSystemAdminMarker) continue;
      entries[code] = EffectivePermissionEntry(
        code: code,
        granted: true,
        source: baseSource(code),
      );
    }
    // المحجوب: كل `deny` فردي (سواء كان الكود سيُمنح من غيره أم لا).
    for (final code in denied) {
      entries[code] = EffectivePermissionEntry(
        code: code,
        granted: false,
        source: PermissionSource.individualDeny,
      );
    }
    final list = entries.values.toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    return list;
  }
}
