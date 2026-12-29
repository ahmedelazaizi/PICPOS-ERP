import 'dart:collection';

import '../../../domain/reporting/reporting.dart';
import '../analysis/report_analysis_state.dart';
import '../filters/report_filter_draft.dart';
import '../grid/report_grid_columns.dart';
import '../grid/report_grid_layout.dart';

/// أين وصل تنفيذ التقرير المفتوح.
enum ReportRunStatus {
  /// لم يُطلب بعد: الفلاتر جاهزة ولا أرقام.
  idle,

  /// أول تنفيذ بفلاتر جديدة: لا أرقام سابقة تُعرض.
  loading,

  /// صفحة أو فرز آخر للنتيجة نفسها: الصفوف باقية حتى تصل الجديدة.
  refreshing,
  ready,
  failed,
  denied,
}

/// حالة تقرير واحد منذ فُتح. تبقى حين ينتقل المستخدم إلى تقرير أو مستند ويعود.
class ReportSession {
  ReportSession({
    required this.definition,
    required this.columns,
    required this.initialLayout,
    required this.defaultSort,
    required this.draft,
  })  : layout = initialLayout,
        sort = defaultSort;

  final ReportDefinition definition;

  /// كل ما يحق للمستخدم إظهاره، بترتيب التعريف.
  final List<ReportGridColumn> columns;
  final ReportGridLayout initialLayout;
  final List<ReportSort> defaultSort;

  /// يكتمل بعد قراءة التخطيط المحفوظ.
  late final Future<void> layoutLoaded;
  bool layoutTouched = false;
  ReportGridLayout layout;

  ReportFilterDraft draft;

  /// الفلاتر التي خرجت منها [result]؛ الفرز والصفحات تُنفَّذ بها لا بـ[draft].
  ReportFilterDraft? applied;
  List<ReportSort> sort;
  String? groupBy;
  String search = '';
  int page = 1;
  int pageSize = 50;

  ReportRunStatus status = ReportRunStatus.idle;
  ReportResult? result;

  /// صفوف اختيرت للتصدير: موضعها في كل النتائج ← قيمها كما عُرضت. تبقى عند تصفح
  /// الصفحات، ويمسحها كل تنفيذ يغيّر الترتيب أو النتائج.
  final SplayTreeMap<int, Map<String, Object?>> selection = SplayTreeMap();

  /// العرض المختار فوق النتيجة: رسم أو مقارنة. `null` = الجدول.
  String? viewId;
  final ReportAnalysisState analysis = ReportAnalysisState();

  /// العرض المحفوظ المفتوح، كي يعدّله «حفظ العرض».
  SavedReportView? saved;

  /// اسم التقرير كما يراه المستخدم: للمخصص اسم عرضه بعد حفظه.
  String get title => definition.isCustom
      ? saved?.name ?? definition.title()
      : definition.title();

  /// أسباب رفض الفلاتر الحالية، قبل أي استعلام.
  List<ReportIssue> issues = const [];

  /// رسالة آخر فشل.
  String? failure;

  /// رقم آخر تنفيذ: نتيجة أقدم منه تصل متأخرة فتُهمل.
  int run = 0;

  bool get isBusy =>
      status == ReportRunStatus.loading ||
      status == ReportRunStatus.refreshing;

  /// هل غيّر المستخدم الفلاتر بعد آخر تنفيذ؟
  bool get hasPendingFilters => applied != null && applied != draft;

  /// الأعمدة الظاهرة بترتيب رسمها.
  List<ReportGridColumn> get visibleColumns {
    final byId = {for (final c in columns) c.id: c};
    return [for (final id in layout.visible) byId[id]!];
  }

  /// أعمدة يصح التجميع بها مع بقاء الصفوف: ما يتكرر بين صفوف التقرير.
  List<ReportGridColumn> get groupableColumns => [
        for (final c in visibleColumns)
          if (_repeats(c)) c,
      ];

  bool _repeats(ReportGridColumn column) =>
      !definition.groupBy.contains(column.id) &&
      switch (column.field?.type) {
        ReportFieldType.entity ||
        ReportFieldType.choice ||
        ReportFieldType.date ||
        ReportFieldType.month =>
          true,
        _ => false,
      };

  /// الفرز المرسل: عمود المجموعة أولاً كي تتجاور صفوفها عبر الصفحات، ولا فرز
  /// بعمود مخفي.
  List<ReportSort> get effectiveSort {
    final visible = layout.visible.toSet();
    final group = groupBy;
    return [
      if (group != null)
        sort.where((s) => s.id == group).firstOrNull ?? ReportSort(group),
      for (final s in sort)
        if (s.id != group && visible.contains(s.id)) s,
    ];
  }

  /// طلب التنفيذ من الفلاتر المطبَّقة. يرمي [ReportRejected] لفترة مقلوبة.
  ReportRequest request(ReportFilterDraft filters) {
    final visible = visibleColumns;
    final group = groupBy;
    return ReportRequest(
      reportId: definition.id,
      period: filters.period,
      asOf: filters.asOf,
      filters: filters.values,
      comparison: filters.comparison,
      columns: [
        for (final c in visible)
          if (!c.isMeasure) c.id,
      ],
      measures: [
        for (final c in visible)
          if (c.isMeasure) c.id,
      ],
      groupBy: definition.isCustom && definition.groupBy.isNotEmpty
          ? definition.groupBy
          : null,
      sort: effectiveSort,
      subtotalBy: [?group],
      search: search.isEmpty ? null : search,
      page: page,
      pageSize: pageSize,
    );
  }
}
