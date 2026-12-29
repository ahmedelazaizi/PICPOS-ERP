import '../../../core/logging/app_logger.dart';
import '../../../data/database/database.dart';
import '../../../domain/printing/company_identity.dart';
import '../../../domain/reporting/reporting.dart';
import '../report_center_service.dart';
import '../user_report_grants.dart';

/// بيانات ملف التقرير على الرئيسي والمستقل: كل الصفوف بالصلاحية والنطاق أنفسهما
/// اللذين يُعرض بهما الجدول، فالتكلفة المحجوبة لا تصل إلى الملف.
class ReportExportService {
  ReportExportService(this.reports);

  final ReportCenterService reports;

  Future<ReportExportData> load(
    ReportRequest request, {
    required ReportUse use,
    required int userId,
    int? selectedRows,
    Set<String> approved = const {},
    ReportOrigin? origin,
  }) async {
    final result = await reports.run(
      selectedRows == null ? request.whole() : request.firstRow(),
      userId: userId,
      approved: approved,
      origin: origin,
      use: use,
      selectedRows: selectedRows,
    );
    return ReportExportData(
      result: result,
      company: await _company(),
      branches: await _branches(request, userId, approved),
      filterNames: await _filterNames(request, userId),
    );
  }

  Future<ReportCompany> _company() async {
    Future<String?> read(String key) async {
      final value = (await reports.db.getSettingValue(key))?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    return ReportCompany(
      name: await read('company_name') ?? '',
      nameEn: await read(kCompanyNameEnSetting),
      phone: await read('company_phone'),
      address: await read('company_address'),
      taxId: await read('company_tax_id'),
      crNumber: await read(kCompanyCrNumberSetting),
    );
  }

  /// الفروع المختارة، أو نطاق المستخدم: ملف مستخدم مقيَّد لا يقول «كل الفروع».
  Future<List<String>?> _branches(
    ReportRequest request,
    int userId,
    Set<String> approved,
  ) async {
    final definition = reports.registry.report(request.reportId)!;
    final chosen = definition.filtersFor(request)[kBranchFilterId];
    final wanted = chosen == null
        ? (await UserReportGrants.load(reports.db, userId, approved: approved))
            .forReport(definition)
            .allowedBranchIds
        : {if (chosen is Iterable<Object?>) ...chosen else chosen};
    if (wanted == null) return null;
    return [
      for (final b in await reports.db.select(reports.db.branches).get())
        if (wanted.contains(b.id)) b.name,
    ];
  }

  Future<Map<String, List<String>>> _filterNames(
    ReportRequest request,
    int userId,
  ) async {
    final names = <String, List<String>>{};
    for (final MapEntry(:key, :value) in request.filters.entries) {
      final filter = reports.registry.filter(key);
      if (filter == null ||
          key == kBranchFilterId ||
          filter.kind == ReportFilterKind.choice ||
          filter.kind == ReportFilterKind.number) {
        continue;
      }
      final values = value is Iterable<Object?> ? value : [value];
      final labels = await _labels(filter, request, userId);
      names[key] = [for (final v in values) labels[v] ?? '$v'];
    }
    return names;
  }

  /// تعذر قراءة الاسم لا يُسقط الملف: يُكتب المعرّف مكانه.
  Future<Map<Object, String>> _labels(
    ReportFilter filter,
    ReportRequest request,
    int userId,
  ) async {
    final parent = request.filters[filter.dependsOn];
    try {
      return {
        for (final option in await reports.options(filter.id,
            parentValues: [
              if (parent is Iterable<Object>) ...parent else ?parent,
            ],
            userId: userId))
          option.value: option.label,
      };
    } catch (error, stack) {
      AppLogger.instance
          .error('تعذرت قراءة أسماء الفلتر ${filter.id}', error, stack);
      return const {};
    }
  }
}

/// تصدير مستخدم هذا الجهاز على الرئيسي والمستقل.
class HostReportExports implements ReportExportSource {
  HostReportExports(this.service, this.userId);

  final ReportExportService service;
  final int userId;

  @override
  Future<ReportExportData> load(
    ReportRequest request, {
    required ReportUse use,
    int? selectedRows,
  }) =>
      service.load(request,
          use: use, userId: userId, selectedRows: selectedRows);
}
