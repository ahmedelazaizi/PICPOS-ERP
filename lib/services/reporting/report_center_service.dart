import 'dart:convert';

import '../../core/config/app_config.dart';
import '../../core/edition/edition_features.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/database/database.dart';
import '../../data/reporting/all_report_sources.dart';
import '../../data/reporting/engine/local_report_engine.dart';
import '../../data/reporting/options/local_report_filter_options.dart';
import '../../data/reporting/remote/report_wire.dart';
import '../../domain/reporting/reporting.dart';
import '../e_invoicing/einvoice_gate_reader.dart';
import 'user_report_grants.dart';

/// من أين جاء الطلب، لسطر التدقيق.
typedef ReportOrigin = ({String? device, String? address});

/// تنفيذ التقارير على الرئيسي والمستقل. مدخل واحد لمسار الشبكة ولواجهة الجهاز
/// نفسه: الصلاحية والنطاق من القاعدة، وسطر تدقيق لكل تنفيذ ولكل رفض صلاحية.
class ReportCenterService {
  ReportCenterService(
    this.db, {
    ReportRegistry? registry,
    Future<ReportEnvironment> Function()? environment,
  })  : registry = registry ?? ReportRegistry.standard,
        _environment = environment ?? (() => hostEnvironment(db));

  final AppDatabase db;
  final ReportRegistry registry;
  final Future<ReportEnvironment> Function() _environment;

  static Future<ReportEnvironment> hostEnvironment(AppDatabase db) async =>
      ReportEnvironment(
        isLite: !editionAllows(EditionFeature.financialStatements),
        featureEnabled: AppConfig.features.flag,
        eInvoicePlatform: await _eInvoicePlatform(db),
      );

  static Future<String?> _eInvoicePlatform(AppDatabase db) async {
    if (!(await readEInvoiceGate(db.getSettingValue)).effective) return null;
    for (final platform in const ['eta', 'jofotara']) {
      final config = await db.getActiveEInvoiceConfig(platform);
      if (config != null && config.isEnabled) return platform;
    }
    return null;
  }

  /// رموز مشروطة يفتح بها المستخدم التقرير بعد موافقة مسؤول.
  Future<List<String>> awaitingApproval(
    String reportId,
    int userId, {
    ReportUse use = ReportUse.view,
  }) async {
    final report = registry.report(reportId);
    if (report == null) return const [];
    return (await UserReportGrants.load(db, userId)).awaitingApproval(report,
        extra: [if (use.makesFile) PermissionCodes.reportsExport]);
  }

  Future<ReportResult> run(
    ReportRequest request, {
    required int userId,
    ReportOrigin? origin,
    Set<String> approved = const {},
    ReportUse use = ReportUse.view,
    int? selectedRows,
  }) async {
    final report = registry.report(request.reportId);
    final access = report == null
        ? UserReportGrants.denied
        : (await UserReportGrants.load(db, userId, approved: approved))
            .forReport(report);
    final ReportResult result;
    try {
      if (use.makesFile &&
          report != null &&
          access.canOpen(report) &&
          !access.can(PermissionCodes.reportsExport)) {
        throw ReportRejected(const [
          ReportIssue(ReportIssueCode.permissionDenied,
              PermissionCodes.reportsExport),
        ]);
      }
      result = await LocalReportEngine(
        db,
        registry: registry,
        environment: await _environment(),
        sources: allReportSources(db),
      ).run(request, access: access);
    } on ReportRejected catch (rejected) {
      if (isDenial(rejected)) {
        await _audit(request, userId, origin,
            action: 'report_denied',
            text: 'رفض تقرير',
            details: {'reasons': '${rejected.issues}'});
      }
      rethrow;
    }
    await _audit(request, userId, origin,
        action: use.auditAction,
        text: use.auditText,
        details: {
          'execution_id': result.executionId,
          'rows': selectedRows ?? result.rowCount,
          'selected_only': ?(selectedRows == null ? null : true),
          'branches': access.allowedBranchIds?.toList() ?? 'all',
        });
    return result;
  }

  Future<List<ReportFilterOption>> options(
    String filterId, {
    required List<Object> parentValues,
    required int userId,
  }) async {
    final filter = registry.filter(filterId);
    if (filter == null) {
      throw ReportRejected([
        ReportIssue(ReportIssueCode.unknownFilter, filterId),
      ]);
    }
    final environment = await _environment();
    final reports = [
      for (final r in registry.definitions)
        if (r.filters.contains(filterId) && environment.allows(r)) r,
    ];
    final grants = await UserReportGrants.load(db, userId);
    // لا أسماء موظفين ولا عملاء لمن لا يفتح تقريراً يصفّي بهم.
    if (!grants.opensAnyOf(reports)) {
      throw ReportRejected([
        ReportIssue(ReportIssueCode.permissionDenied, filterId),
      ]);
    }
    return LocalReportFilterOptions(db).load(filter,
        access: grants.forAnyOf(reports), parentValues: parentValues);
  }

  static bool isDenial(ReportRejected rejected) => rejected.issues.any((i) =>
      i.code == ReportIssueCode.permissionDenied ||
      i.code == ReportIssueCode.branchOutOfScope);

  Future<void> _audit(
    ReportRequest request,
    int userId,
    ReportOrigin? origin, {
    required String action,
    required String text,
    required Map<String, Object?> details,
  }) async {
    final user = await db.getUserByIdRaw(userId);
    final title =
        registry.report(request.reportId)?.title() ?? request.reportId;
    await db.logActivity(
      userId: userId,
      userName: user?.displayName ?? '#$userId',
      action: action,
      entityType: 'report',
      description: '$text: $title',
      newValue: jsonEncode({...ReportWire.request(request), ...details}),
      ipAddress: origin?.address,
      deviceInfo: origin?.device,
    );
  }
}

/// تقارير الرئيسي والمستقل لواجهة هذا الجهاز. الصلاحية من القاعدة لا مما
/// تمرره الواجهة.
class HostReportCenter implements ReportEngine, ReportFilterOptionSource {
  HostReportCenter(this.service, this.userId);

  final ReportCenterService service;
  final int userId;

  @override
  Future<ReportResult> run(
    ReportRequest request, {
    required ReportAccess access,
  }) =>
      service.run(request, userId: userId);

  @override
  Future<List<ReportFilterOption>> load(
    ReportFilter filter, {
    required ReportAccess access,
    required List<Object> parentValues,
  }) =>
      service.options(filter.id, parentValues: parentValues, userId: userId);
}
