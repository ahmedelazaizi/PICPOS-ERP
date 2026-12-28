import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/permissions/permission_codes.dart';
import '../../domain/models/report_access.dart';
import 'auth_providers.dart';
import 'branch_scope_provider.dart';

/// صلاحياتُ المستخدم الحاليّ في التقارير، تُقرأ وقتَ كلِّ استدعاء.
/// بلا مستخدمٍ: يفشل مغلقاً (المشتركُ وحدَه، وبلا تكلفة ولا رواتب).
Future<ReportAccess> resolveReportAccess(Ref ref) async {
  final userId = ref.read(authProvider).user?.id;
  if (userId == null) return const ReportAccess(userId: -1);
  final codes = await ref.read(currentUserPermissionsProvider.future);
  final scope = await ref.read(branchScopeProvider.future);
  final admin = codes.contains('system_admin') || codes.contains('*');
  return ReportAccess(
    userId: userId,
    isAdmin: admin,
    canViewCost: admin || codes.contains(PermissionCodes.productsCostView),
    canViewPayroll: admin || codes.contains(PermissionCodes.hrPayrollView),
    allowedBranchIds: scope.allowedBranchIds,
  );
}
