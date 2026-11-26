// تقرير «الصلاحية الفعلية» لـ(مستخدم، فرع) مع سبب كل كود (schema 201، بند 10).
// بلا واجهة: يُستعمل لاحقاً في P3-ب2. المنطق النقي في
// `core/permissions/permissions_effective_report.dart`.

import '../../../core/permissions/permissions_effective_report.dart';
import '../database.dart';

extension PermissionsEffectiveReportDao on AppDatabase {
  Future<List<EffectivePermissionEntry>> getEffectivePermissionReport(
    int userId,
    int branchId,
  ) async {
    final user = await getUserByIdRaw(userId);
    if (user == null) return const [];
    final inputs = (await loadBranchPermissionInputs(user, branchId,
        always: true))!;
    final admin = inputs.branchGroup?.isSystemAdmin ??
        inputs.userGroup.isSystemAdmin;
    return EffectivePermissionReport.build(
      userId: userId,
      userGroup: inputs.userGroup,
      branchGroup: inputs.branchGroup,
      grants: inputs.grants,
      branchId: branchId,
      allCodes: admin
          ? (await getAllPermissions()).map((p) => p.code)
          : const [],
    );
  }
}
