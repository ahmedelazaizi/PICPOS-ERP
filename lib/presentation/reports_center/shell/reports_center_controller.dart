import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/config/feature_key.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/logging/app_logger.dart';
import '../../../domain/reporting/reporting.dart';
import '../drill/report_drill.dart';
import '../filters/report_filter_draft.dart';
import '../grid/report_grid_columns.dart';
import '../grid/report_grid_layout.dart';
import 'report_session.dart';

/// حالة مركز التقارير: ما فُتح، وفلاتره، ونتيجته.
///
/// لا استعلام إلا من [run]، أو من تغيير فرز وصفحة وبحث وأعمدة على نتيجة قائمة،
/// وهذه تُنفَّذ بالفلاتر المطبَّقة لا بالمعدَّلة. الصلاحيات ثابتة طوال عمر
/// المتحكم: تغيّرها يعني متحكماً جديداً، فلا تبقى نتيجة لا يحق عرضها.
class ReportsCenterController extends ChangeNotifier {
  ReportsCenterController({
    required ReportEngine engine,
    required this.optionSource,
    required this.layoutStore,
    required this.access,
    required this.environment,
    ReportRegistry? registry,
    DateTime Function()? clock,
  })  : _engine = engine,
        registry = registry ?? ReportRegistry.standard,
        _now = clock ?? DateTime.now {
    section = sections.firstOrNull;
  }

  final ReportEngine _engine;
  final ReportFilterOptionSource optionSource;
  final ReportGridLayoutStore layoutStore;
  final ReportAccess access;
  final ReportEnvironment environment;
  final ReportRegistry registry;
  final DateTime Function() _now;

  DateTime get today => _now();

  late final List<ReportDefinition> reports =
      registry.available(access, environment);

  /// أقسام فيها تقرير واحد على الأقل يراه المستخدم.
  late final List<ReportSection> sections = [
    for (final s in ReportSection.values)
      if (reports.any((r) => r.section == s)) s,
  ];

  final Map<String, ReportSession> _sessions = {};
  final Map<String, Map<Object, String>> _optionLabels = {};

  ReportSection? section;
  ReportSession? _current;
  ReportIssue? _blocked;
  bool _disposed = false;

  ReportSession? get current => _current;

  /// سبب رفض فتح التقرير المطلوب (من مفضلة قديمة أو رابط).
  ReportIssue? get blocked => _blocked;

  List<ReportDefinition> reportsIn(ReportSection section) => [
        for (final r in reports)
          if (r.section == section) r,
      ];

  void selectSection(ReportSection value) {
    if (section == value) return;
    section = value;
    notifyListeners();
  }

  /// يفتح التقرير بفلاتره الافتراضية، أو كما تركه المستخدم. لا يستعلم.
  void open(String reportId) {
    final definition = registry.report(reportId);
    final issue = _openIssue(definition, reportId);
    _blocked = issue;
    if (issue != null) {
      _current = null;
    } else {
      section = definition!.section;
      _current = _sessions.putIfAbsent(reportId, () => _newSession(definition));
    }
    notifyListeners();
  }

  /// يفتح تقريراً من المصمم بشكله في [config]. لكل فتح جلسة جديدة: تقريران من
  /// مصدر واحد لا يتشاركان أعمدة ولا نتيجة.
  void openCustom(String sourceId, ReportViewConfig config) {
    final base = registry.report(sourceId);
    final issue = _openIssue(base, sourceId);
    _blocked = issue;
    _current = issue == null
        ? _newSession(shapeCustomReport(registry, base!, config))
        : null;
    notifyListeners();
  }

  ReportIssue? _openIssue(ReportDefinition? definition, String reportId) {
    if (definition == null) {
      return ReportIssue(ReportIssueCode.unknownReport, reportId);
    }
    if (!environment.allows(definition)) {
      return ReportIssue(ReportIssueCode.unavailableReport, reportId);
    }
    return access.canOpen(definition)
        ? null
        : ReportIssue(ReportIssueCode.permissionDenied, reportId);
  }

  ReportSession _newSession(ReportDefinition definition) {
    final columns = reportGridColumns(registry, definition, access);
    final session = ReportSession(
      definition: definition,
      columns: columns,
      initialLayout: ReportGridLayout.initial(
        columns.map((c) => c.id),
        [
          ...definition.columns,
          ...registry.visibleMeasures(definition, access),
        ],
      ),
      defaultSort: registry.defaultSort(definition, access),
      draft: ReportFilterDraft.initial(definition, _now()),
    );
    // أعمدة المخصص من تصميمه، لا من تفضيل محفوظ على الجهاز.
    session.layoutTouched = definition.isCustom;
    session.layoutLoaded = _loadLayout(session);
    return session;
  }

  Future<void> _loadLayout(ReportSession session) async {
    try {
      final saved = await layoutStore.load(session.definition.id);
      if (saved == null || session.layoutTouched) return;
      session.layout = saved.reconciledWith(session.initialLayout);
      _changed();
    } catch (error, stack) {
      // الأعمدة الافتراضية تكفي؛ ولا يُمنع التقرير لتعذر قراءة تفضيل عرض.
      AppLogger.instance.error('تعذرت قراءة أعمدة التقرير', error, stack);
    }
  }

  // ── الفلاتر ──────────────────────────────────────────────────────────────

  /// فلاتر [definition] المعروضة. «لايت» بلا ميزة الفروع لا يُسأل فيه عن فرع.
  List<ReportFilter> filtersOf(ReportDefinition definition) => [
        for (final id in definition.filters)
          if (id != kBranchFilterId || _hasBranches) registry.filter(id)!,
      ];

  bool get _hasBranches =>
      !environment.isLite ||
      environment.featureEnabled(FeatureKey.enterpriseBranches);

  void setDraft(ReportFilterDraft draft) {
    final session = _current;
    if (session == null || session.draft == draft) return;
    session
      ..draft = draft
      ..issues = const [];
    notifyListeners();
  }

  void resetFilters() {
    final session = _current;
    if (session == null) return;
    setDraft(ReportFilterDraft.initial(session.definition, _now()));
  }

  // ── العروض المحفوظة ──────────────────────────────────────────────────────

  /// يضبط التقرير المفتوح كما حُفظ، ولا يستعلم. ما لم يعد متاحاً للمستخدم من
  /// الأعمدة والفلاتر يسقط.
  void applyView(SavedReportView view) {
    final session = _current;
    if (session == null || session.definition.id != view.reportId) return;
    final config = view.config;
    final definition = session.definition;
    final period = config.relativePeriod?.resolve(_now());
    final today = _now();
    final known = {for (final c in session.columns) c.id};
    session
      ..saved = view
      ..draft = ReportFilterDraft(
        from: period?.from ?? config.from,
        to: period?.to ?? config.to,
        asOf: definition.timing == ReportTiming.asOf
            ? config.asOf ?? DateTime(today.year, today.month, today.day)
            : null,
        comparison: config.comparison,
        values: {
          for (final MapEntry(:key, :value) in config.filters.entries)
            if (definition.filters.contains(key)) key: value,
        },
      )
      ..layout = ReportGridLayout(
        order: config.order,
        hidden: config.hidden,
        pinned: config.pinned,
      ).reconciledWith(session.initialLayout)
      ..layoutTouched = true
      ..sort = [
        for (final s in config.sort)
          if (known.contains(s.id)) s,
      ]
      ..search = ''
      ..selection.clear()
      ..page = 1
      ..applied = null
      ..result = null
      ..issues = const []
      ..failure = null
      ..status = ReportRunStatus.idle
      // نتيجة طلب سابق تصل متأخرة فتُهمل.
      ..run += 1;
    if (session.sort.isEmpty) session.sort = session.defaultSort;
    session.groupBy = session.groupableColumns
        .where((c) => c.id == config.groupBy)
        .firstOrNull
        ?.id;
    session.analysis.clear();
    notifyListeners();
  }

  /// التقرير كما يعرضه الجدول الآن. [relativePeriod] يحفظ الفترة متحركة مع
  /// اليوم بدل تاريخيها.
  ReportViewConfig captureView({ReportRelativePeriod? relativePeriod}) {
    final session = _current!;
    final filters = session.applied ?? session.draft;
    final today = _now();
    final asOf = filters.asOf;
    final isToday = asOf != null &&
        asOf == DateTime(today.year, today.month, today.day);
    return ReportViewConfig(
      relativePeriod: relativePeriod,
      from: relativePeriod == null ? filters.from : null,
      to: relativePeriod == null ? filters.to : null,
      asOf: isToday ? null : asOf,
      comparison: filters.comparison,
      filters: filters.values,
      order: session.layout.order,
      hidden: session.layout.hidden,
      pinned: session.layout.pinned,
      groupBy: session.groupBy,
      rows: session.definition.isCustom ? session.definition.groupBy : const [],
      sort: session.sort,
    );
  }

  void setSavedView(SavedReportView? view) {
    _current?.saved = view;
    notifyListeners();
  }

  // ── الرسم والمقارنة والتفاصيل ────────────────────────────────────────────

  void showView(String? viewId) {
    final session = _current;
    if (session == null || session.viewId == viewId) return;
    session.viewId = viewId;
    notifyListeners();
  }

  /// استعلام بجانب الجدول بالصلاحيات نفسها. لا يغيّر النتيجة المعروضة.
  Future<ReportResult> analyse(ReportRequest request) async {
    try {
      return await _engine.run(request, access: access);
    } catch (error, stack) {
      if (error is! ReportRejected) {
        AppLogger.instance
            .error('فشل تحليل التقرير ${request.reportId}', error, stack);
      }
      rethrow;
    }
  }

  /// يرسم من جديد بعد تغيير في [ReportSession.analysis].
  void analysisChanged() => _changed();

  ReportDrillPath drillPathOf(ReportSession session) =>
      ReportDrillPath(registry, session, hasBranches: _hasBranches);

  /// المستوى التالي بعد ضغط سجل في آخر مستوى مفتوح.
  void drillInto(ReportSession session, ReportDrillStep step) {
    final levels = session.analysis.drill;
    levels.add(drillPathOf(session).after(levels.last.steps, step));
    _changed();
  }

  /// يفتح العرض [viewId] على تفاصيل سجل ضُغط في الرسم.
  void drillFrom(ReportSession session, ReportDrillStep step, String viewId) {
    final path = drillPathOf(session);
    session.analysis.drill = [path.first, path.after(const [], step)];
    session.viewId = viewId;
    _changed();
  }

  /// رسالة فشل للمستخدم؛ نص الاستثناء للسجل وحده.
  static String failureText(Object error) => error is ReportRejected
      ? {for (final i in error.issues) i.message}.join('\n')
      : tr('تعذر تنفيذ التقرير. تحقق من الاتصال ثم أعد المحاولة.');

  /// أسماء الخيارات المختارة، تُحفظ عند عرضها كي يظهر الاسم لا الرقم.
  void rememberOptions(String filterId, Iterable<ReportFilterOption> options) {
    final labels = _optionLabels.putIfAbsent(filterId, () => {});
    for (final option in options) {
      labels[option.value] = option.label;
    }
  }

  /// اسم القيمة المختارة، أو `null` حين لم تُحمَّل خيارات الفلتر بعد.
  String? optionLabel(ReportFilter filter, Object value) =>
      filter.options.where((o) => o.value == value).firstOrNull?.label() ??
      _optionLabels[filter.id]?[value];

  Future<List<ReportFilterOption>> loadOptions(
    ReportFilter filter,
    ReportFilterDraft draft,
  ) async {
    if (filter.kind == ReportFilterKind.choice) {
      return [
        for (final o in filter.options) ReportFilterOption(o.value, o.label()),
      ];
    }
    final parent = filter.dependsOn;
    final loaded = await optionSource.load(
      filter,
      access: access,
      parentValues: parent == null ? const [] : draft.valuesOf(parent),
    );
    final branches = access.allowedBranchIds;
    final options = filter.id != kBranchFilterId || branches == null
        ? loaded
        : [
            for (final o in loaded)
              if (branches.contains(o.value)) o,
          ];
    rememberOptions(filter.id, options);
    return options;
  }

  // ── التنفيذ ──────────────────────────────────────────────────────────────

  /// زر «عرض التقرير»: يفحص الفلاتر، وينفّذ الصفحة الأولى بها إن صحّت.
  Future<void> run() async {
    final session = _current;
    if (session == null) return;
    await session.layoutLoaded;
    if (_disposed) return;
    final draft = session.draft;
    final issues = _issuesOf(session, draft);
    if (issues.isNotEmpty) {
      session.issues = issues;
      notifyListeners();
      return;
    }
    session
      ..applied = draft
      ..selection.clear()
      ..page = 1
      ..result = null;
    await _execute(session, ReportRunStatus.loading);
  }

  List<ReportIssue> _issuesOf(ReportSession session, ReportFilterDraft draft) {
    try {
      return registry.check(session.request(draft),
          access: access, environment: environment);
    } on ReportRejected catch (rejected) {
      return rejected.issues;
    }
  }

  /// يعيد آخر تنفيذ فشل بالطلب نفسه.
  Future<void> retry() async {
    final session = _current;
    if (session?.applied == null) return run();
    await _execute(session!, ReportRunStatus.loading);
  }

  Future<void> _execute(ReportSession session, ReportRunStatus status) async {
    final run = ++session.run;
    if (status == ReportRunStatus.loading) session.analysis.clear();
    session
      ..status = status
      ..issues = const []
      ..failure = null;
    _changed();
    ReportResult? result;
    var outcome = ReportRunStatus.ready;
    String? failure;
    try {
      result = await _engine.run(session.request(session.applied!),
          access: access);
    } on ReportRejected catch (rejected) {
      final denied = rejected.issues
          .any((i) => i.code == ReportIssueCode.permissionDenied);
      outcome = denied ? ReportRunStatus.denied : ReportRunStatus.failed;
      failure = failureText(rejected);
    } catch (error, stack) {
      AppLogger.instance.error(
          'فشل تنفيذ التقرير ${session.definition.id}', error, stack);
      outcome = ReportRunStatus.failed;
      failure = failureText(error);
    }
    if (run != session.run) return;
    // الفشل يمسح النتيجة السابقة: لا تُعرض أرقام قديمة على أنها محدَّثة.
    session
      ..status = outcome
      ..result = result
      ..failure = failure;
    _changed();
  }

  /// تغيير على نتيجة قائمة: يُعاد التنفيذ بالفلاتر المطبَّقة. وقبل أول تنفيذ
  /// يُحفظ التغيير وحده.
  void _refresh(ReportSession session, {bool firstPage = true}) {
    if (firstPage) {
      session
        ..page = 1
        ..selection.clear();
    }
    if (session.applied == null) {
      notifyListeners();
      return;
    }
    unawaited(_execute(
      session,
      session.result == null
          ? ReportRunStatus.loading
          : ReportRunStatus.refreshing,
    ));
  }

  // ── الجدول ───────────────────────────────────────────────────────────────

  /// يعكس اتجاه الفرز بعمود واحد. و[additive] فرز متعدد: يُبقي بقية الأعمدة،
  /// والضغطة الثالثة تُسقط العمود منه.
  void toggleSort(String columnId, {bool additive = false}) {
    final session = _current;
    if (session == null) return;
    final shown = session.effectiveSort;
    final at = shown.indexWhere((s) => s.id == columnId);
    final next = switch (at < 0 ? null : shown[at].descending) {
      null => ReportSort(columnId),
      false => ReportSort(columnId, descending: true),
      true => additive ? null : ReportSort(columnId),
    };
    if (additive) {
      session.sort = [
        for (final (i, s) in shown.indexed)
          if (i != at) s else ?next,
        if (at < 0) next!,
      ];
    } else {
      session.sort = [?next];
    }
    if (session.sort.isEmpty) session.sort = session.defaultSort;
    _refresh(session);
  }

  void setGroupBy(String? columnId) {
    final session = _current;
    if (session == null || session.groupBy == columnId) return;
    session.groupBy = columnId;
    _refresh(session);
  }

  void setSearch(String text) {
    final session = _current;
    final wanted = text.trim();
    if (session == null || session.search == wanted) return;
    session.search = wanted;
    _refresh(session);
  }

  void goToPage(int page) {
    final session = _current;
    final result = session?.result;
    if (result == null || session!.isBusy) return;
    final target = page.clamp(1, result.pageCount);
    if (target == session.page) return;
    session.page = target;
    _refresh(session, firstPage: false);
  }

  void setPageSize(int size) {
    final session = _current;
    if (session == null || session.pageSize == size) return;
    session.pageSize = size;
    _refresh(session);
  }

  /// يختار الصف [index] من الصفحة المعروضة أو يتركه.
  void toggleRow(int index) => _select([index]);

  /// كل صفوف الصفحة: يختارها، أو يتركها حين تكون كلها مختارة.
  void togglePageRows() =>
      _select([for (var i = 0; i < _pageRows; i++) i]);

  void clearSelection() {
    _current?.selection.clear();
    notifyListeners();
  }

  int get _pageRows => _current?.result?.rows.length ?? 0;

  /// مواضع الصفوف المختارة في الصفحة المعروضة.
  Set<int> get selectedOnPage {
    final session = _current, result = session?.result;
    if (result == null) return const {};
    final first = (result.page - 1) * result.pageSize;
    return {
      for (final at in session!.selection.keys)
        if (at >= first && at < first + result.rows.length) at - first,
    };
  }

  void _select(List<int> rows) {
    final session = _current, result = session?.result;
    if (result == null || session!.isBusy) return;
    final first = (result.page - 1) * result.pageSize;
    final all = rows.every((i) => session.selection.containsKey(first + i));
    for (final i in rows) {
      if (all) {
        session.selection.remove(first + i);
      } else {
        session.selection[first + i] = result.rows[i];
      }
    }
    notifyListeners();
  }

  /// الترتيب والتثبيت عرض فقط. أما إظهار عمود أو إخفاؤه فيغيّر ما يُستعلم عنه
  /// وما يُبحث فيه، فيُعاد التنفيذ.
  void setLayout(ReportGridLayout layout) {
    final session = _current;
    if (session == null || session.layout == layout) return;
    final before = session.layout.visible.toSet();
    session
      ..layout = layout
      ..layoutTouched = true;
    final after = layout.visible.toSet();
    if (!after.contains(session.groupBy)) session.groupBy = null;
    unawaited(_saveLayout(session));
    if (setEquals(before, after)) {
      notifyListeners();
    } else {
      _refresh(session);
    }
  }

  Future<void> _saveLayout(ReportSession session) async {
    if (session.definition.isCustom) return;
    final layout = session.layout;
    try {
      await layoutStore.save(session.definition.id,
          layout == session.initialLayout ? null : layout);
    } catch (error, stack) {
      AppLogger.instance.error('تعذر حفظ أعمدة التقرير', error, stack);
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
