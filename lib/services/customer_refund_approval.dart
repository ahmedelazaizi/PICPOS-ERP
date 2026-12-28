// من يحقّ له سندُ «استرداد عميل»، وبموافقة مَن (قرار المالك 28-12).
//
// المنحُ بلا شرط يصرف. والمشروطُ يصرف بموافقة مستخدمٍ آخر: مدير النظام، أو من يملك
// `customer_refund` بلا شرط. وغيرُ الممنوح لا ترفعه موافقة. قاعدةٌ واحدة للبيع
// السريع وسند الخزينة، على المضيف والجهاز المستقلّ.
import '../core/i18n/tr.dart';
import '../core/permissions/manager_approval_rules.dart';
import '../core/permissions/permission_codes.dart';
import '../data/database/database.dart';
import '../data/database/permission_grant_mode.dart';
import 'manager_approval_ledger.dart';

/// موافقةٌ تحقّق منها هذا الملفّ. [fromLedger]: من حوار هذا الجهاز لا من إثبات
/// المضيف الموقَّع، فتُسحب بعد السند.
typedef CustomerRefundApproval = ({int id, String name, bool fromLedger});

extension CustomerRefundAuthority on AppDatabase {
  /// يرمي [PermissionDeniedException]، أو يعيد من وافق، أو `null` لمن لا يحتاج
  /// موافقة. [approverUserId] من إثبات المضيف؛ وبدونه تُقرأ موافقةُ هذا الجهاز.
  Future<CustomerRefundApproval?> requireCustomerRefundAuthority({
    required int? userId,
    required int? branchId,
    int? approverUserId,
  }) async {
    const code = PermissionCodes.customerRefund;
    final actor = userId ?? 0;
    final mode = actor <= 0
        ? kGrantModeNone
        : await userGrantMode(actor, code, branchId: branchId);
    if (mode == PermissionCodes.grantAllow) return null;
    if (mode != PermissionCodes.grantConditional) {
      throw PermissionDeniedException(
        code,
        'permission_denied:$code — ليس لديك '
        'صلاحية سند صرف للعميل (استرداد العربون) ($code)',
      );
    }
    final id = approverUserId ??
        ManagerApprovalLedger.instance.approverFor(code, requesterId: actor);
    final approver = id == null
        ? null
        : await (select(users)..where((u) => u.id.equals(id)))
            .getSingleOrNull();
    if (approver == null ||
        !approver.isActive ||
        approver.isLocked ||
        !ManagerApprovalRules.canApprove(
          approverId: approver.id,
          requesterId: actor,
          approverPermissions:
              await getUserPermissionCodes(approver.id, branchId: branchId),
          permission: code,
        )) {
      throw PermissionDeniedException(
          code, tr('سند الصرف يحتاج موافقة المدير'));
    }
    return (
      id: approver.id,
      name: approver.displayName,
      fromLedger: approverUserId == null,
    );
  }
}
