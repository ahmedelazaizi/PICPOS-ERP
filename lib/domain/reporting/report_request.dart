import 'report_contract.dart';
import 'report_period.dart';

/// فرز بحقل أو مقياس. القائمة تعني فرزاً متعدداً بترتيبها.
class ReportSort {
  const ReportSort(this.id, {this.descending = false});

  final String id;
  final bool descending;
}

/// طلب تنفيذ. القوائم الفارغة من القيمة (`null`) تعني افتراضي التعريف.
///
/// التصدير يرسل الطلب نفسه مع [allRows]، فيخرج الملف من الفلاتر نفسها.
class ReportRequest {
  const ReportRequest({
    required this.reportId,
    this.period,
    this.asOf,
    this.filters = const {},
    this.columns,
    this.measures,
    this.groupBy,
    this.sort,
    this.subtotalBy = const [],
    this.search,
    this.comparison,
    this.page = 1,
    this.pageSize = 50,
    this.allRows = false,
  });

  /// ما يُفتح به التقرير، وما يعيده زر «إعادة الضبط».
  factory ReportRequest.initial(ReportDefinition definition, DateTime now) =>
      ReportRequest(
        reportId: definition.id,
        period: definition.timing == ReportTiming.period
            ? definition.defaultPeriod.resolve(now)
            : null,
        asOf: definition.timing == ReportTiming.asOf
            ? DateTime(now.year, now.month, now.day)
            : null,
        filters: definition.defaults,
        comparison: definition.defaultComparison,
      );

  static const int maxPageSize = 500;

  final String reportId;
  final ReportPeriod? period;

  /// لتقارير الأرصدة: نهاية هذا اليوم.
  final DateTime? asOf;

  /// معرّف الفلتر ← قيمة أو قائمة قيم. الغائب = الكل ضمن نطاق المستخدم.
  final Map<String, Object> filters;
  final List<String>? columns;
  final List<String>? measures;

  /// يدمج الصفوف: صف واحد لكل قيمة.
  final List<String>? groupBy;
  final List<ReportSort>? sort;

  /// يُبقي الصفوف ويضيف مجموعاً فرعياً لكل قيمة، من كل النتائج لا من الصفحة.
  final List<String> subtotalBy;

  /// بحث نصي في الأعمدة المعروضة ضمن كامل النتائج.
  final String? search;
  final ReportComparison? comparison;
  final int page;
  final int pageSize;

  /// كل النتائج بلا ترقيم.
  final bool allRows;

  /// الطلب نفسه لكل النتائج: ما يُصدَّر ويُطبع.
  ReportRequest whole() => _paged(all: true);

  /// صف واحد: لفحص الصلاحية ورأس الملف حين تكون الصفوف معروضة أصلاً.
  ReportRequest firstRow() => _paged(size: 1);

  ReportRequest _paged({int? size, bool all = false}) => ReportRequest(
        reportId: reportId,
        period: period,
        asOf: asOf,
        filters: filters,
        columns: columns,
        measures: measures,
        groupBy: groupBy,
        sort: sort,
        subtotalBy: subtotalBy,
        search: search,
        pageSize: size ?? pageSize,
        allRows: all,
      );
}
