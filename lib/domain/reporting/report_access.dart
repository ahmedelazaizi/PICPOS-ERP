import '../../core/config/feature_key.dart';
import '../../core/permissions/permission_codes.dart';
import 'report_contract.dart';

/// صلاحيات من يشغّل التقرير ونطاق فروعه، كما هي وقت التشغيل.
class ReportAccess {
  const ReportAccess({required this.can, this.allowedBranchIds});

  final bool Function(String permissionCode) can;

  /// `null` = كل الفروع.
  final Set<int>? allowedBranchIds;

  bool canOpen(ReportDefinition definition) =>
      can(PermissionCodes.reportsView) && definition.permissions.every(can);

  bool canSee(ReportMeasure measure) {
    final code = measure.permission;
    return code == null || can(code);
  }
}

/// الإصدار والميزات والدولة على هذا الجهاز.
class ReportEnvironment {
  const ReportEnvironment({
    required this.isLite,
    required this.featureEnabled,
    required this.eInvoicePlatform,
  });

  final bool isLite;
  final bool Function(FeatureKey key) featureEnabled;
  final String? eInvoicePlatform;

  bool allows(ReportDefinition definition) {
    final a = definition.availability;
    final feature = a.feature, liteFeature = a.liteFeature;
    if (isLite && a.hiddenInLite) return false;
    if (isLite && liteFeature != null && !featureEnabled(liteFeature)) {
      return false;
    }
    if (feature != null && !featureEnabled(feature)) return false;
    return !a.needsEInvoicePlatform || eInvoicePlatform != null;
  }
}
