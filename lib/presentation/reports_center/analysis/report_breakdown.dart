import 'dart:math' as math;

import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/reporting.dart';
import '../grid/report_value_format.dart';
import '../shell/report_session.dart';

/// قيمة واحدة من تقسيم النتائج: فرع أو عميل أو يوم.
class BreakdownItem {
  const BreakdownItem({
    required this.key,
    required this.label,
    required this.totals,
    this.recordId,
    this.day,
  });

  /// يميّز سجلين باسم واحد، ويطابق السجل نفسه بين فترتين.
  final Object key;
  final String label;
  final Map<String, num?> totals;
  final int? recordId;
  final DateTime? day;
}

/// تقسيم كل النتائج بحقل واحد، ومعه إجماليها من التنفيذ نفسه.
class Breakdown {
  const Breakdown({
    required this.items,
    required this.totals,
    required this.format,
    required this.currencyCode,
  });

  final List<BreakdownItem> items;
  final Map<String, num?> totals;
  final ReportValueFormat format;
  final String currencyCode;

  /// تنازلياً بقيمة [measureId]، وغير المحسوب آخراً.
  List<BreakdownItem> ranked(String measureId) => [...items]..sort((a, b) {
      final x = a.totals[measureId], y = b.totals[measureId];
      if (x == null || y == null) return x == y ? 0 : (x == null ? 1 : -1);
      return y.compareTo(x);
    });
}

/// ما يُرسم وما يُقارَن في تقرير مفتوح، وطلباته.
///
/// المجاميع كلها من المحرك بالفلاتر والبحث المطبَّقين على الجدول، ولا يُجمع
/// هنا إلا «أخرى» في الرسم.
class ReportBreakdowns {
  ReportBreakdowns(this.registry, this.session);

  final ReportRegistry registry;
  final ReportSession session;

  /// تُحسب بعد التجميع بحقلها هي، فلا يصح التقسيم بها.
  static bool _derived(String id) =>
      id == 'customer_segment' || id.startsWith('last_');
  static const _preferred = [
    'branch', 'cost_center', 'date', 'month', 'customer', 'supplier', //
  ];

  static bool isTime(ReportField field) =>
      field.type == ReportFieldType.date || field.type == ReportFieldType.month;

  static bool _divides(ReportField field) =>
      !_derived(field.id) &&
      (isTime(field) ||
          field.type == ReportFieldType.entity ||
          field.type == ReportFieldType.choice);

  Set<String> get _visible =>
      {for (final c in session.visibleColumns) c.id};

  /// الظاهر في الجدول أولاً ثم بقية حقول المصدر. مع بحث نصي يبقى الظاهر وحده:
  /// البحث يعمل في الأعمدة المعروضة، وعمود زائد يغيّر ما يطابقه.
  late final List<ReportField> dimensions = [
    for (final field in session.visibleColumns.map((c) => c.field).nonNulls)
      if (_divides(field)) field,
    if (session.search.isEmpty)
      for (final id
          in registry.dataset(session.definition.datasetId)!.fieldIds)
        if (!_visible.contains(id) && _divides(registry.field(id)!))
          registry.field(id)!,
  ];

  /// مقاييس الجدول التي لها إجمالي. النسبة تُقارَن ولا تُرسم حصصاً.
  late final List<ReportMeasure> measures = [
    for (final c in session.visibleColumns)
      if (c.hasTotal) c.measure!,
  ];

  late final List<ReportMeasure> chartMeasures = [
    for (final m in measures)
      if (m.aggregation != ReportAggregation.ratio) m,
  ];

  ReportField? dimension(String? wanted, {bool time = true}) {
    final options = [
      for (final f in dimensions)
        if (time || !isTime(f)) f,
    ];
    return options.where((f) => f.id == wanted).firstOrNull ??
        options
            .where((f) => session.definition.groupBy.contains(f.id))
            .firstOrNull ??
        _preferred
            .expand((id) => options.where((f) => f.id == id))
            .firstOrNull ??
        options.firstOrNull;
  }

  ReportMeasure? measure(String? wanted, List<ReportMeasure> among) =>
      among.where((m) => m.id == wanted).firstOrNull ??
      among
          .where((m) => m.id == session.definition.kpis.firstOrNull)
          .firstOrNull ??
      among.firstOrNull;

  String queryKey(ReportField? by, ReportPeriod? period) => [
        'breakdown', by?.id, period, session.search, //
        for (final c in session.visibleColumns) c.id,
      ].join('|');

  /// طلب المجاميع حسب [by] لفترة الجدول، أو لفترة مرجعية.
  ReportRequest request(ReportField? by, {ReportPeriod? period}) {
    final applied = session.applied!;
    final base = session.request(applied);
    // البحث يلزمه صفوف الجدول نفسها؛ ومن دونه صف لكل قيمة يكفي.
    final asTable = by == null || session.search.isNotEmpty;
    return ReportRequest(
      reportId: base.reportId,
      period: period ?? base.period,
      asOf: base.asOf,
      filters: base.filters,
      columns: asTable ? base.columns : [by.id],
      groupBy: asTable ? base.groupBy : [by.id],
      measures: base.measures,
      sort: const [],
      subtotalBy: [?by?.id],
      search: base.search,
      pageSize: 1,
    );
  }

  Breakdown read(ReportResult result, ReportField? by) {
    final format = ReportValueFormat(decimalPlaces: result.decimalPlaces);
    return Breakdown(
      totals: result.totals,
      format: format,
      currencyCode: result.currencyCode,
      items: [
        if (by != null)
          for (final s in result.subtotals)
            if (s.keys[by.id] case final value)
              BreakdownItem(
                key: s.keys['${by.id}.id'] ?? value ?? '',
                label: value == null || value == ''
                    ? tr('غير محدد')
                    : format.field(by, value),
                recordId: s.keys['${by.id}.id'] as int?,
                day: value is DateTime ? value : null,
                totals: s.totals,
              ),
      ],
    );
  }

  /// أيام الفترة كلها، ومنها ما لا حركة فيه: غيابه يوهم أن الخط متصل.
  List<BreakdownItem> timeline(
    Breakdown breakdown,
    ReportField by,
    ReportMeasure measure,
  ) {
    final days = [
      for (final i in breakdown.items)
        if (i.day != null) i,
    ]..sort((a, b) => a.day!.compareTo(b.day!));
    final period = session.applied?.period;
    if (by.id != 'date' ||
        period == null ||
        period.days > _maxDays ||
        measure.aggregation != ReportAggregation.sum) {
      return days;
    }
    final known = {for (final i in days) i.day!: i};
    return [
      for (var n = 0; n < period.days; n++)
        if (DateTime(period.from.year, period.from.month, period.from.day + n)
            case final day)
          known[day] ??
              BreakdownItem(
                key: day,
                label: breakdown.format.field(by, day),
                totals: {measure.id: 0},
                day: day,
              ),
    ];
  }

  static const int _maxDays = 400;
}

/// قيمة مقياس عدداً صحيحاً لحساب النسب. الكميات والمعدلات تحمل كسوراً،
/// والنسبة لا تتغير بضرب الطرفين.
int wholeOf(ReportMeasure measure, num value) => switch (measure.type) {
      ReportValueType.quantity ||
      ReportValueType.times =>
        (value * 1000000).round(),
      _ => value.toInt(),
    };

/// صف مقارنة: القيمة ومرجعها. `null` = غير محسوبة.
class ComparisonRow {
  const ComparisonRow({
    required this.label,
    required this.current,
    required this.reference,
    this.item,
  });

  final String label;
  final num? current;
  final num? reference;
  final BreakdownItem? item;

  num? get difference =>
      current == null || reference == null ? null : current! - reference!;

  /// بدالة التغير الوحيدة في المركز.
  String change(ReportMeasure measure) => current == null || reference == null
      ? reportNotCalculable
      : ReportChange(
          reference: wholeOf(measure, reference!),
          current: wholeOf(measure, current!),
        ).text;
}

/// صفوف الفترتين معاً: سجل بيع في إحداهما وحدها يظهر، والأخرى صفر.
List<ComparisonRow> comparePeriods(
  Breakdown current,
  Breakdown reference,
  ReportMeasure measure,
) {
  num? empty = measure.aggregation == ReportAggregation.ratio ? null : 0;
  final before = {for (final i in reference.items) i.key: i};
  final now = {for (final i in current.items) i.key};
  return [
    for (final i in current.ranked(measure.id))
      ComparisonRow(
        label: i.label,
        current: i.totals[measure.id],
        reference:
            before.containsKey(i.key) ? before[i.key]!.totals[measure.id] : empty,
        item: i,
      ),
    for (final i in reference.ranked(measure.id))
      if (!now.contains(i.key))
        ComparisonRow(
          label: i.label,
          current: empty,
          reference: i.totals[measure.id],
          item: i,
        ),
  ];
}

/// أعلى [shown] قيمة، ومجموع ما بعدها في «أخرى» فلا ينقص الرسم عن الجدول.
({List<BreakdownItem> top, int others, num othersTotal}) topOf(
  Breakdown breakdown,
  String measureId,
  int shown,
) {
  final ranked = breakdown.ranked(measureId);
  // سطر واحد زائد يُرسم كما هو بدل «أخرى (1)».
  final cut = ranked.length <= shown + 1 ? ranked.length : shown;
  final rest = ranked.skip(cut);
  return (
    top: ranked.sublist(0, math.min(cut, ranked.length)),
    others: rest.length,
    othersTotal: rest.fold<num>(0, (sum, i) => sum + (i.totals[measureId] ?? 0)),
  );
}
