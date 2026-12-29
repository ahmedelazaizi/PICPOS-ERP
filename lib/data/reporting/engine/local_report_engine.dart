import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../domain/reporting/reporting.dart';
import '../../database/database.dart';
import 'report_aggregator.dart';
import 'report_fact.dart';
import 'report_source.dart';

/// منفّذ التقارير على قاعدة هذا الجهاز (الرئيسي والمستقل).
///
/// الترتيب ثابت: تحقق المسجّل ← نطاق الفروع ← قراءة من لقطة واحدة ← حذف
/// المحجوب ← تجميع على كل النتائج ← اقتطاع الصفحة.
class LocalReportEngine implements ReportEngine {
  LocalReportEngine(
    this.db, {
    required this.environment,
    required List<ReportSource> sources,
    ReportRegistry? registry,
    DateTime Function()? clock,
  })  : registry = registry ?? ReportRegistry.standard,
        _clock = clock ?? DateTime.now,
        _sources = {
          for (final s in sources)
            for (final id in s.datasetIds) id: s,
        };

  final AppDatabase db;
  final ReportEnvironment environment;
  final ReportRegistry registry;
  final DateTime Function() _clock;
  final Map<String, ReportSource> _sources;

  @override
  Future<ReportResult> run(
    ReportRequest request, {
    required ReportAccess access,
  }) async {
    registry.ensureValid(request, access: access, environment: environment);
    final definition = registry.report(request.reportId)!;
    final source = _sources[definition.datasetId];
    if (source == null) {
      throw ReportRejected([
        ReportIssue(ReportIssueCode.unavailableReport, request.reportId),
      ]);
    }
    final groupBy = request.groupBy ?? definition.groupBy;
    final columns = {...groupBy, ...request.columns ?? definition.columns}
        .toList();
    final measures =
        request.measures ?? registry.visibleMeasures(definition, access);
    final kpiIds = registry.visibleKpis(definition, access);
    final sorts = request.sort ??
        [
          for (final s in registry.defaultSort(definition, access))
            if (columns.contains(s.id) || measures.contains(s.id)) s,
        ];

    ReportQuery queryFor(ReportPeriod? period) => ReportQuery(
          definition: definition,
          period: period,
          filters: definition.filtersFor(request),
          allowedBranchIds: access.allowedBranchIds,
          asOf: request.asOf,
        );
    final query = queryFor(request.period);
    final comparison = request.comparison;
    final (facts, reference) = await _snapshot(() async {
      return (
        await source.load(query),
        comparison == null
            ? null
            : await source
                .load(queryFor(comparison.referenceFor(request.period!))),
      );
    });

    final aggregator = ReportAggregator(registry);
    final grouped = aggregator.group(facts, groupBy, columns);
    source.decorate(query, grouped);
    final matched = aggregator.search(grouped, request.search);
    aggregator.sort(matched, sorts);
    final matchedFacts = [for (final g in matched) ...g.facts];

    final from = request.allRows ? 0 : (request.page - 1) * request.pageSize;
    final page = request.allRows
        ? matched
        : matched.skip(from).take(request.pageSize).toList();

    return ReportResult(
      executionId: const Uuid().v4(),
      reportId: definition.id,
      extractedAt: _clock(),
      currencyCode: AppConstants.currencyCode,
      decimalPlaces: AppConstants.decimalPlaces,
      rows: [
        for (final g in page) _row(aggregator, g, columns, measures),
      ],
      rowCount: matched.length,
      page: request.allRows ? 1 : request.page,
      pageSize: request.allRows
          ? (matched.isEmpty ? 1 : matched.length)
          : request.pageSize,
      totals: aggregator.valuesOf(
        measures.where((id) =>
            registry.measure(id)!.aggregation != ReportAggregation.rowOnly),
        matchedFacts,
      ),
      kpis: aggregator.valuesOf(kpiIds, matchedFacts),
      subtotals:
          aggregator.subtotals(matched, request.subtotalBy, measures),
      referenceKpis: reference == null
          ? null
          : aggregator.valuesOf(kpiIds, [
              for (final g in aggregator.search(
                  aggregator.group(reference, groupBy, columns),
                  request.search))
                ...g.facts,
            ]),
    );
  }

  static Map<String, Object?> _row(
    ReportAggregator aggregator,
    ReportGroup group,
    List<String> columns,
    List<String> measures,
  ) {
    final row = <String, Object?>{};
    for (final id in columns) {
      final ReportCell? cell = group.cells[id];
      row[id] = cell?.value;
      if (cell?.id != null) row['$id.id'] = cell!.id;
    }
    row.addAll(aggregator.valuesOf(measures, group.facts));
    return row;
  }

  /// لقطة قراءة واحدة: معاملة، وعلى PostgreSQL بعزل يثبّت ما قُرئ.
  Future<T> _snapshot<T>(Future<T> Function() body) {
    final nested = db.isInTransaction;
    return db.transaction(() async {
      if (db.isPostgres && !nested) {
        await db.customStatement(
            'SET TRANSACTION ISOLATION LEVEL REPEATABLE READ');
      }
      return body();
    });
  }
}
