import '../../domain/models/nav_search.dart';
import '../../domain/reporting/reporting.dart';
import '../providers/screen_prefill.dart';
import 'filters/report_filter_draft.dart';
import 'shell/reports_center_controller.dart';

/// القسم الذي يعنيه [categoryId]: اسم قسم في المسجّل، أو فئة من الكتالوج السابق
/// ما زال المساعد يرسلها.
ReportSection? reportSectionOf(String categoryId) =>
    ReportSection.values.asNameMap()[categoryId] ??
    switch (categoryId) {
      'returns' || 'branches' || 'analytics' => ReportSection.sales,
      'customers' || 'suppliers' || 'reps' => ReportSection.parties,
      'cashbox' || 'taxes' => ReportSection.accounting,
      'users' || 'audit' => ReportSection.control,
      _ => null,
    };

/// التقرير الذي يُفتح لمعرّف [requestedId]، حالياً كان أو سابقاً. لسابق حلّت
/// محله تقارير عدة يُفتح أول ما يراه المستخدم منها، وإلا فأولها ليظهر سبب منعه.
/// والمجهول يعود كما هو، فيعرض المركز أنه غير موجود.
String reportIdFor(ReportsCenterController center, String requestedId) {
  final targets = center.registry.resolveLegacy(requestedId);
  final open = center.reports.map((r) => r.id).toSet();
  return targets.where((r) => open.contains(r.id)).firstOrNull?.id ??
      targets.firstOrNull?.id ??
      requestedId;
}

/// هل صار المعرّف السابق شاشة إدارة لا تقريراً؟
bool opensUsersScreen(String requestedId) => kReplacedReports
    .any((r) => r.legacyId == requestedId && r.screen != null);

/// فلاتر التقرير المفتوح بعد تعبئة المساعد. الاسم الذي لا يطابق سجلاً واحداً
/// يُترك فارغاً ويعود `isComplete` بلا: المستخدم يختار، ولا يُخمَّن عنه.
Future<({ReportFilterDraft draft, bool isComplete})> prefilledDraft(
  ReportsCenterController center,
  ScreenPrefill prefill,
) async {
  final session = center.current!;
  final definition = session.definition;
  var draft = _dated(session.draft, definition, prefill);
  var isComplete = true;
  for (final (query, ids) in [
    (prefill.partyQuery, _partyFilters(prefill.partyKind)),
    (prefill.productQuery, const ['product']),
    (prefill.accountQuery, const ['account']),
  ]) {
    if (query == null) continue;
    final filterId = ids.where(definition.filters.contains).firstOrNull;
    if (filterId == null) continue;
    final options =
        await center.loadOptions(center.registry.filter(filterId)!, draft);
    final match = _singleMatch(options, query);
    if (match == null) {
      isComplete = false;
    } else {
      draft = draft.withValues(filterId, [match.value], center.registry);
    }
  }
  return (draft: draft, isComplete: isComplete);
}

List<String> _partyFilters(String? kind) => switch (kind) {
      'customer' => const ['customer'],
      'supplier' => const ['supplier'],
      _ => const ['customer', 'supplier'],
    };

ReportFilterDraft _dated(
  ReportFilterDraft draft,
  ReportDefinition definition,
  ScreenPrefill prefill,
) {
  DateTime day(DateTime t) => DateTime(t.year, t.month, t.day);
  final range = prefill.range, until = prefill.asOf ?? prefill.range?.end;
  if (until == null) return draft;
  return switch (definition.timing) {
    ReportTiming.asOf => draft.withAsOf(day(until)),
    ReportTiming.current => draft,
    // «حتى تاريخ» في تقرير فترة: من أول عامه.
    ReportTiming.period => draft.withPeriod(
        from: range == null ? DateTime(until.year) : day(range.start),
        to: day(until),
      ),
  };
}

ReportFilterOption? _singleMatch(
  List<ReportFilterOption> options,
  String query,
) {
  final wanted = normalizeArabicForSearch(query);
  final exact = [
    for (final o in options)
      if (normalizeArabicForSearch(o.label) == wanted) o,
  ];
  if (exact.isNotEmpty) return exact.length == 1 ? exact.single : null;
  final partial = [
    for (final o in options)
      if (normalizeArabicForSearch(o.label).contains(wanted)) o,
  ];
  return partial.length == 1 ? partial.single : null;
}
