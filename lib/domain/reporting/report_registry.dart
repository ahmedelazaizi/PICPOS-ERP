import '../../core/edition/effective_edition.dart';
import 'catalog/lite_report_catalog.dart';
import 'catalog/report_datasets.dart';
import 'catalog/report_definitions.dart';
import 'catalog/report_fields.dart';
import 'catalog/report_filters.dart';
import 'catalog/report_measures.dart';
import 'custom/custom_reports.dart';
import 'replaced_reports.dart';
import 'report_access.dart';
import 'report_contract.dart';
import 'report_rejection.dart';
import 'report_request.dart';

/// المسجّل الموحد: يفحص التعريفات عند بنائه، والطلبات قبل تنفيذها.
class ReportRegistry {
  /// يرمي [ReportContractError] بكل المشكلات معاً.
  ReportRegistry({
    required List<ReportField> fields,
    required List<ReportMeasure> measures,
    required List<ReportFilter> filters,
    required List<ReportDataset> datasets,
    required List<ReportDefinition> definitions,
    List<CustomReportSource> customSources = const [],
  }) {
    final problems = <String>[];
    _fields = _index('field', fields, (f) => f.id, problems);
    _measures = _index('measure', measures, (m) => m.id, problems);
    _filters = _index('filter', filters, (f) => f.id, problems);
    _datasets = _index('dataset', datasets, (d) => d.id, problems);
    _definitions = _index('definition', definitions, (d) => d.id, problems);
    _checkMeasures(problems);
    // المصادر والتعريفات تُقرأ عبر المقاييس، فلا معنى لفحصها فوق مقياس معطوب.
    if (problems.isEmpty) _checkDatasets(problems);
    if (problems.isEmpty) {
      for (final d in definitions) {
        _checkDefinition(d, problems);
      }
    }
    if (problems.isEmpty) {
      _custom = {
        for (final s in customSources) s.datasetId: _customBase(s, problems),
      };
    }
    if (problems.isNotEmpty) throw ReportContractError(problems);
  }

  /// مسجّل الإصدار الحالي. «لايت» بلا أعمدة المحاسبة وفلاترها.
  static ReportRegistry get standard =>
      EffectiveEdition.isLite ? _lite : _full;

  static final ReportRegistry _full =
      _build(reportDatasets(), reportDefinitions());

  static final ReportRegistry _lite = _build(
    liteReportDatasets(reportDatasets(), reportDefinitions()),
    liteReportDefinitions(reportDefinitions()),
  );

  static ReportRegistry _build(
    List<ReportDataset> datasets,
    List<ReportDefinition> definitions,
  ) =>
      ReportRegistry(
        fields: reportFields(),
        measures: reportMeasures(),
        filters: reportFilters(),
        datasets: datasets,
        definitions: definitions,
        customSources: customReportSources(),
      );

  late final Map<String, ReportField> _fields;
  late final Map<String, ReportMeasure> _measures;
  late final Map<String, ReportFilter> _filters;
  late final Map<String, ReportDataset> _datasets;
  late final Map<String, ReportDefinition> _definitions;

  /// أسس تقارير المصمم بمعرّف مصدرها. لا تدخل [definitions]: ليست تقارير تُعرض
  /// في قائمة أو بحث.
  late final Map<String, ReportDefinition> _custom;

  Iterable<ReportDefinition> get definitions => _definitions.values;
  Iterable<ReportMeasure> get measures => _measures.values;

  /// تقرير من القائمة، أو أساس تقرير مخصص بمعرّف مصدره.
  ReportDefinition? report(String id) => _definitions[id] ?? _custom[id];
  ReportDataset? dataset(String id) => _datasets[id];
  ReportField? field(String id) => _fields[id];
  ReportMeasure? measure(String id) => _measures[id];
  ReportFilter? filter(String id) => _filters[id];

  /// التقارير التي حلّت محل معرّف من الكتالوج القديم (مفضلة أو أخيرة محفوظة).
  /// فارغة لمعرّف مجهول أو لمدخل صار شاشة لا تقريراً.
  List<ReportDefinition> resolveLegacy(String legacyId) {
    final own = _definitions[legacyId];
    if (own != null) return [own];
    for (final r in kReplacedReports) {
      if (r.legacyId == legacyId) {
        return [for (final id in r.reportIds) _definitions[id]!];
      }
    }
    return const [];
  }

  /// ما يظهر في القائمة والبحث لهذا المستخدم على هذا الجهاز.
  List<ReportDefinition> available(
    ReportAccess access,
    ReportEnvironment environment,
  ) =>
      [
        for (final d in definitions)
          if (environment.allows(d) && access.canOpen(d)) d,
      ];

  /// مقاييس [definition] الافتراضية بعد حذف المحجوب عن المستخدم.
  List<String> visibleMeasures(
    ReportDefinition definition,
    ReportAccess access,
  ) =>
      _visible(definition.measures, access);

  List<String> visibleKpis(ReportDefinition definition, ReportAccess access) =>
      _visible(definition.kpis, access);

  /// الفرز الافتراضي بلا مقياس محجوب: ترتيب الصفوف به يكشف قيمته النسبية.
  List<ReportSort> defaultSort(
    ReportDefinition definition,
    ReportAccess access,
  ) =>
      [
        for (final s in definition.sort)
          if (_measures[s.id] == null || access.canSee(_measures[s.id]!)) s,
      ];

  List<String> _visible(List<String> measureIds, ReportAccess access) => [
        for (final id in measureIds)
          if (access.canSee(_measures[id]!)) id,
      ];

  void ensureValid(
    ReportRequest request, {
    required ReportAccess access,
    required ReportEnvironment environment,
  }) {
    final issues = check(request, access: access, environment: environment);
    if (issues.isNotEmpty) throw ReportRejected(issues);
  }

  /// أسباب رفض [request]، أو قائمة فارغة. المجهول والمحجوب يعودان وحدهما، فلا
  /// يُعرف من بقية الأسباب شيء عن تقرير لا يراه المستخدم.
  List<ReportIssue> check(
    ReportRequest request, {
    required ReportAccess access,
    required ReportEnvironment environment,
  }) {
    ReportIssue issue(ReportIssueCode code, [String? subject]) =>
        ReportIssue(code, subject ?? request.reportId);

    final definition = report(request.reportId);
    if (definition == null) return [issue(ReportIssueCode.unknownReport)];
    if (!environment.allows(definition)) {
      return [issue(ReportIssueCode.unavailableReport)];
    }
    if (!access.canOpen(definition)) {
      return [issue(ReportIssueCode.permissionDenied)];
    }
    final dataset = _datasets[definition.datasetId]!;
    return [
      ..._timingIssues(request, definition, issue),
      ..._filterIssues(request, definition, access, issue),
      ..._columnIssues(request, definition, dataset, access, issue),
      if (request.page < 1 ||
          request.pageSize < 1 ||
          request.pageSize > ReportRequest.maxPageSize)
        issue(ReportIssueCode.invalidPage),
    ];
  }

  Iterable<ReportIssue> _timingIssues(
    ReportRequest request,
    ReportDefinition definition,
    _IssueOf issue,
  ) sync* {
    final isPeriod = definition.timing == ReportTiming.period;
    if (isPeriod && request.period == null) {
      yield issue(ReportIssueCode.missingPeriod);
    }
    if (definition.timing == ReportTiming.asOf && request.asOf == null) {
      yield issue(ReportIssueCode.missingDate);
    }
    if (!isPeriod && request.period != null) {
      yield issue(ReportIssueCode.periodNotSupported);
    }
    if (!isPeriod && request.comparison != null) {
      yield issue(ReportIssueCode.comparisonNotSupported);
    }
  }

  Iterable<ReportIssue> _filterIssues(
    ReportRequest request,
    ReportDefinition definition,
    ReportAccess access,
    _IssueOf issue,
  ) sync* {
    for (final MapEntry(key: id, :value) in request.filters.entries) {
      if (definition.locked.containsKey(id)) {
        yield issue(ReportIssueCode.lockedFilter, id);
      } else if (!definition.filters.contains(id)) {
        yield issue(ReportIssueCode.unknownFilter, id);
      } else if (!_filters[id]!.accepts(value)) {
        yield issue(ReportIssueCode.invalidFilterValue, id);
      } else if (id == kBranchFilterId && !_branchesAllowed(value, access)) {
        yield issue(ReportIssueCode.branchOutOfScope, id);
      }
    }
    for (final id in definition.requiredFilters) {
      if (!request.filters.containsKey(id)) {
        yield issue(ReportIssueCode.missingFilter, id);
      }
    }
  }

  static bool _branchesAllowed(Object value, ReportAccess access) {
    final allowed = access.allowedBranchIds;
    if (allowed == null) return true;
    final wanted = value is Iterable<Object?> ? value : [value];
    return wanted.every(allowed.contains);
  }

  Iterable<ReportIssue> _columnIssues(
    ReportRequest request,
    ReportDefinition definition,
    ReportDataset dataset,
    ReportAccess access,
    _IssueOf issue,
  ) sync* {
    for (final id in {...?request.columns, ...?request.groupBy}) {
      if (!dataset.fieldIds.contains(id)) {
        yield issue(ReportIssueCode.unknownField, id);
      }
    }
    for (final id in {...?request.measures}) {
      final measure = _measures[id];
      if (measure == null) {
        yield issue(ReportIssueCode.unknownMeasure, id);
      } else if (!measure.fits(dataset.grain, _measures)) {
        yield issue(ReportIssueCode.grainMismatch, id);
      } else if (!dataset.measureIds.contains(id)) {
        yield issue(ReportIssueCode.unknownMeasure, id);
      } else if (!access.canSee(measure)) {
        yield issue(ReportIssueCode.permissionDenied, id);
      }
    }
    final measures = request.measures ?? visibleMeasures(definition, access);
    final shown = {...request.columns ?? definition.columns, ...measures};
    for (final s in request.sort ?? const <ReportSort>[]) {
      if (!shown.contains(s.id)) yield issue(ReportIssueCode.invalidSort, s.id);
    }
    for (final id in request.subtotalBy) {
      if (!shown.contains(id) || !dataset.fieldIds.contains(id)) {
        yield issue(ReportIssueCode.unknownField, id);
      }
    }
  }

  // ── فحص التعريفات ────────────────────────────────────────────────────────

  ReportDefinition _customBase(
    CustomReportSource source,
    List<String> problems,
  ) {
    final template = _definitions[source.templateId]!;
    final base =
        customReportBase(source, template, _datasets[source.datasetId]!);
    if (_definitions.containsKey(base.id)) {
      problems.add('custom source ${base.id} is also a report');
    }
    if (template.datasetId != base.datasetId) {
      problems.add('custom source ${base.id}: template on another dataset');
    }
    _checkDefinition(base, problems);
    return base;
  }

  static Map<String, T> _index<T>(
    String kind,
    List<T> items,
    String Function(T) idOf,
    List<String> problems,
  ) {
    final map = <String, T>{};
    for (final item in items) {
      final id = idOf(item);
      if (map.containsKey(id)) problems.add('duplicate $kind: $id');
      map[id] = item;
    }
    return map;
  }

  void _checkMeasures(List<String> problems) {
    for (final m in _measures.values) {
      for (final part in [m.numerator, m.denominator]) {
        if (part == null) continue;
        final target = _measures[part];
        if (target == null || target.aggregation == ReportAggregation.ratio) {
          problems.add('measure ${m.id}: bad ratio part $part');
        }
      }
    }
  }

  void _checkDatasets(List<String> problems) {
    for (final d in _datasets.values) {
      final where = 'dataset ${d.id}';
      _checkKnown('$where field', d.fieldIds, _fields, problems);
      _checkKnown('$where filter', d.filterIds, _filters, problems);
      for (final id in d.measureIds) {
        _checkGrain(where, id, d, problems);
      }
    }
  }

  void _checkGrain(
    String where,
    String measureId,
    ReportDataset dataset,
    List<String> problems,
  ) {
    final measure = _measures[measureId];
    if (measure == null) {
      problems.add('$where: unknown measure $measureId');
    } else if (!measure.fits(dataset.grain, _measures)) {
      problems.add('$where: measure $measureId (${measure.grain.name}) '
          'repeats on grain ${dataset.grain.name}');
    }
  }

  void _checkDefinition(ReportDefinition d, List<String> problems) {
    final where = 'report ${d.id}';
    final dataset = _datasets[d.datasetId];
    if (dataset == null) {
      problems.add('$where: unknown dataset ${d.datasetId}');
      return;
    }
    void subset(String what, Iterable<String> ids, Iterable<String> of) {
      for (final id in ids) {
        if (!of.contains(id)) problems.add('$where: $what $id not available');
      }
    }

    subset('field', {...d.columns, ...d.groupBy}, dataset.fieldIds);
    for (final id in d.measures) {
      _checkGrain(where, id, dataset, problems);
    }
    subset('measure', d.measures, dataset.measureIds);
    subset('kpi', d.kpis, dataset.measureIds);
    subset('sort', d.sort.map((s) => s.id), [...d.columns, ...d.measures]);
    subset('filter', {...d.filters, ...d.locked.keys}, dataset.filterIds);
    subset('filter', {...d.requiredFilters, ...d.defaults.keys}, d.filters);
    subset('grouping column', d.groupBy, d.columns);
    for (final MapEntry(key: id, :value)
        in {...d.defaults, ...d.locked}.entries) {
      final filter = _filters[id];
      if (filter != null && !filter.accepts(value)) {
        problems.add('$where: bad value for filter $id');
      }
    }
    if (d.locked.keys.any(d.filters.contains)) {
      problems.add('$where: a locked filter is also offered to the user');
    }
    if (d.defaultComparison != null && d.timing != ReportTiming.period) {
      problems.add('$where: comparison needs a period');
    }
  }

  static void _checkKnown(
    String what,
    List<String> ids,
    Map<String, Object> known,
    List<String> problems,
  ) {
    for (final id in ids) {
      if (!known.containsKey(id)) problems.add('$what: unknown $id');
    }
  }
}

typedef _IssueOf = ReportIssue Function(ReportIssueCode code, [String? subject]);
