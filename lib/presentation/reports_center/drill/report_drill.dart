import '../../../domain/reporting/reporting.dart';
import '../grid/report_grid_columns.dart';
import '../shell/report_session.dart';

/// ما ضُغط في مستوى سابق: سجل يضيّق ما بعده.
class ReportDrillStep {
  const ReportDrillStep({
    required this.dimension,
    required this.recordId,
    required this.label,
    required this.amount,
  });

  /// معرّف الحقل، وهو معرّف فلتره أيضاً.
  final String dimension;

  /// [kNoRecordId] لمجموعة «بلا عميل» أو «بلا فرع».
  final int recordId;
  final String label;

  /// قيمة المقياس الأول في الصف الذي ضُغط.
  final num? amount;
}

/// مستوى واحد من المسار: صفوف [dimension] بعد تضييق [steps]. الصفحة والفرز
/// يبقيان عند العودة إليه.
class ReportDrillLevel {
  ReportDrillLevel({
    required this.steps,
    required this.dimension,
    required this.sort,
  });

  final List<ReportDrillStep> steps;
  final String dimension;
  List<ReportSort> sort;
  int page = 1;

  String get queryKey => [
        'drill',
        for (final s in steps) '${s.dimension}=${s.recordId}',
        dimension,
        for (final s in sort) '${s.id}:${s.descending}',
        page,
      ].join('|');
}

/// مسار التفاصيل لتقرير: الشركة ← الفرع ← الطرف ← المستند، بحسب ما في مصدره.
/// والمستوى الخامس (الأصناف والقيود) معاينة المستند نفسه.
class ReportDrillPath {
  ReportDrillPath(this.registry, this.session, {required bool hasBranches})
      : dimensions = _dimensions(registry, session.definition, hasBranches);

  static const int pageSize = 50;
  static const String documentField = 'document';
  static const _records = [kBranchFilterId, 'customer', 'supplier'];

  final ReportRegistry registry;
  final ReportSession session;

  /// حقول المستويات بترتيبها. فارغة = لا مسار لهذا التقرير.
  final List<String> dimensions;

  static List<String> _dimensions(
    ReportRegistry registry,
    ReportDefinition definition,
    bool hasBranches,
  ) {
    final fields = registry.dataset(definition.datasetId)!.fieldIds;
    return [
      for (final id in _records)
        if (fields.contains(id) &&
            definition.filters.contains(id) &&
            (id != kBranchFilterId || hasBranches))
          id,
      if (fields.contains(documentField) &&
          ReportDocumentKind.ofDataset(definition.datasetId) != null)
        documentField,
    ];
  }

  /// مقاييس الجدول الظاهرة التي يصح جمعها.
  List<ReportGridColumn> get measures => [
        for (final c in session.visibleColumns)
          if (c.hasTotal) c,
      ];

  bool get isAvailable => dimensions.isNotEmpty && measures.isNotEmpty;

  /// المقياس المكتوب في المسار: المؤشر الأول إن كان ظاهراً في الجدول.
  ReportGridColumn get lead => measures.firstWhere(
        (c) => c.id == session.definition.kpis.firstOrNull,
        orElse: () => measures.first,
      );

  /// هل يُفتح المسار من صف قيمته [dimension]؟
  bool startsAt(String dimension) =>
      isAvailable && dimension != documentField && dimensions.contains(dimension);

  ReportDrillLevel get first => _level(const []);

  /// هل يفتح صف [level] مستوى بعده؟ صف المستند يفتح معاينته لا مستوى.
  bool hasNext(ReportDrillLevel level) =>
      level.steps.length + 1 < dimensions.length;

  ReportDrillLevel after(List<ReportDrillStep> steps, ReportDrillStep step) =>
      _level([...steps, step]);

  ReportDrillLevel _level(List<ReportDrillStep> steps) {
    final taken = {for (final s in steps) s.dimension};
    final dimension = dimensions.firstWhere((d) => !taken.contains(d));
    return ReportDrillLevel(
      steps: steps,
      dimension: dimension,
      sort: [
        if (dimension == documentField)
          const ReportSort('date', descending: true)
        else
          ReportSort(lead.id, descending: true),
      ],
    );
  }

  /// أعمدة المستوى: سجله، وتاريخ المستند، ثم مقاييس الجدول.
  List<ReportGridColumn> columnsOf(ReportDrillLevel level) => [
        ReportGridColumn.field(registry.field(level.dimension)!),
        if (level.dimension == documentField)
          ReportGridColumn.field(registry.field('date')!),
        ...measures,
      ];

  /// بالفلاتر المطبَّقة نفسها؛ والمضغوط يحل محل فلتره. البحث النصي في الجدول
  /// لا يدخل: يبحث في أعمدته لا في أعمدة المستوى.
  ReportRequest requestOf(ReportDrillLevel level) {
    final applied = session.applied!;
    return ReportRequest(
      reportId: session.definition.id,
      period: applied.period,
      asOf: applied.asOf,
      filters: {
        ...applied.values,
        for (final s in level.steps) s.dimension: s.recordId,
      },
      groupBy: [level.dimension],
      columns: [
        for (final c in columnsOf(level))
          if (!c.isMeasure) c.id,
      ],
      measures: [for (final c in measures) c.id],
      sort: level.sort,
      page: level.page,
      pageSize: pageSize,
    );
  }
}
