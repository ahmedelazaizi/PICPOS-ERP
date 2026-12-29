import '../../../core/i18n/tr.dart';
import '../../../core/utils/time_display.dart';
import '../../../domain/reporting/report_value_format.dart';
import '../../../domain/reporting/reporting.dart';
import 'report_sheet.dart';

/// يحوّل نتيجة التقرير إلى [ReportSheet] بالأعمدة الظاهرة وترتيبها.
///
/// [order] معرّفات الأعمدة كما تُرسم؛ وما ليس في النتيجة (محجوب أو لم يُطلب)
/// يسقط. [selection] صفوف اختارها المستخدم من الجدول بدل كل النتائج.
ReportSheet buildReportSheet({
  required ReportExportData data,
  required ReportRequest request,
  required List<String> order,
  List<Map<String, Object?>>? selection,
  ReportRegistry? registry,
  String? title,
}) =>
    _SheetBuilder(
      registry ?? ReportRegistry.standard,
      data,
      request,
      selection,
      title,
    ).build(order);

class _SheetBuilder {
  _SheetBuilder(
      this.registry, this.data, this.request, this.selection, this.title)
      : definition = registry.report(request.reportId)!;

  final ReportRegistry registry;
  final ReportExportData data;
  final ReportRequest request;
  final List<Map<String, Object?>>? selection;

  /// اسم التقرير المخصص؛ والفارغ = اسم التعريف.
  final String? title;
  final ReportDefinition definition;

  ReportResult get result => data.result;

  late final List<Map<String, Object?>> _rows = selection ?? result.rows;

  ReportSheet build(List<String> order) {
    final shown = [
      for (final id in order)
        if (_isInResult(id)) id,
    ];
    final by = selection == null ? request.subtotalBy.firstOrNull : null;
    return ReportSheet(
      title: title ?? definition.title(),
      company: _company(),
      facts: _facts(),
      columns: [
        for (final id in shown)
          if (registry.measure(id) case final measure?)
            ReportSheetColumn.measure(measure.label(), measure.type)
          else
            ReportSheetColumn.field(
                registry.field(id)!.label(), registry.field(id)!.type),
      ],
      rows: [
        for (final row in _rows) [for (final id in shown) _cell(id, row[id])],
      ],
      groups: by == null ? const [] : _groups(by, shown),
      totalsLabel: selection == null
          ? tr('الإجمالي العام')
          : tr('إجمالي الصفوف المحددة'),
      totals: [
        for (final id in shown)
          selection == null ? _total(result.totals, id) : _selectedTotal(id),
      ],
      decimalPlaces: result.decimalPlaces,
      rightToLeft: uiLocaleCode == 'ar',
      landscape: definition.orientation == ReportOrientation.landscape,
      notes: [
        (tr('عدد الصفوف'), ReportValueFormat.count(_rows.length)),
        (tr('العملة'), result.currencyCode),
        (tr('وقت الاستخراج'), formatDateClock(result.extractedAt)),
        (tr('رقم التنفيذ'), result.executionId),
      ],
      pageTemplate: tr('صفحة {p0} من {p1}'),
      emptyText: tr('لا توجد نتائج'),
    );
  }

  /// العمود المحجوب لا مفتاح له في النتيجة أصلاً.
  bool _isInResult(String id) => _rows.isEmpty
      ? registry.field(id) != null || result.totals.containsKey(id)
      : _rows.first.containsKey(id);

  Object? _cell(String id, Object? value) => switch (value) {
        '' => null,
        final DateTime d
            when registry.field(id)?.type == ReportFieldType.dateTime =>
          ReportMoment(d, formatDateClock(d)),
        _ => value,
      };

  num? _total(Map<String, num?> totals, String id) =>
      registry.measure(id)?.aggregation == ReportAggregation.rowOnly
          ? null
          : totals[id];

  /// ما تُجمع قيمه وحده: النسبة والعدّ المميَّز لا يُحسبان من صفوف مختارة.
  num? _selectedTotal(String id) => switch (registry.measure(id)?.aggregation) {
        ReportAggregation.sum || ReportAggregation.balance => _rows.fold<num>(
            0, (sum, row) => sum + (row[id] as num? ?? 0)),
        _ => null,
      };

  List<ReportSheetGroup> _groups(String by, List<String> shown) {
    Object? identity(Map<String, Object?> values) =>
        values['$by.id'] ?? values[by];
    final subtotals = {for (final s in result.subtotals) identity(s.keys): s};
    final column =
        ReportSheetColumn.field('', registry.field(by)!.type);
    final groups = <ReportSheetGroup>[];
    Object? previous;
    for (final (i, row) in _rows.indexed) {
      final key = identity(row);
      if (i > 0 && key == previous) continue;
      previous = key;
      final subtotal = subtotals[key];
      final name = _plainText(column, row[by]);
      groups.add(ReportSheetGroup(
        i,
        subtotal == null
            ? name
            : '$name (${ReportValueFormat.count(subtotal.rowCount)})',
        [
          for (final id in shown)
            subtotal == null ? null : _total(subtotal.totals, id),
        ],
      ));
    }
    return groups;
  }

  String _plainText(ReportSheetColumn column, Object? value) =>
      value is DateTime
          ? column.field == ReportFieldType.month
              ? ReportValueFormat.day(value).substring(0, 7)
              : ReportValueFormat.day(value)
          : value == null || value == ''
              ? ReportValueFormat.empty
              : '$value';

  // ── رأس الملف ────────────────────────────────────────────────────────────

  List<String> _company() {
    final c = data.company;
    String? line(String label, String? value) =>
        value == null ? null : '$label: $value';
    return [
      if (c.name.isNotEmpty) c.name,
      ?c.nameEn,
      ?line(tr('الهاتف'), c.phone),
      ?line(tr('العنوان'), c.address),
      ?line(tr('الرقم الضريبي'), c.taxId),
      ?line(tr('السجل التجاري'), c.crNumber),
    ];
  }

  List<(String, String)> _facts() {
    final period = request.period, asOf = request.asOf;
    final search = request.search;
    final branches = data.branches;
    return [
      if (period != null)
        (
          tr('الفترة'),
          // بلا كلمة عربية بين التاريخين: تقلب الثاني عند الطباعة.
          '${ReportValueFormat.day(period.from)} – '
              '${ReportValueFormat.day(period.to)}'
        ),
      if (asOf != null) (tr('حتى تاريخ'), ReportValueFormat.day(asOf)),
      if (definition.filters.contains(kBranchFilterId))
        (
          tr('الفرع'),
          branches == null
              ? tr('كل الفروع')
              : branches.isEmpty
                  ? ReportValueFormat.empty
                  : branches.join('، ')
        ),
      for (final MapEntry(:key, :value) in request.filters.entries)
        if (key != kBranchFilterId)
          if (registry.filter(key) case final filter?)
            (filter.label(), _filterText(filter, value)),
      if (search != null) (tr('بحث'), search),
    ];
  }

  String _filterText(ReportFilter filter, Object value) {
    final names = data.filterNames[filter.id];
    if (names != null) return names.join('، ');
    final values = value is Iterable<Object?> ? value : [value];
    return [
      for (final v in values)
        filter.options.where((o) => o.value == v).firstOrNull?.label() ?? '$v',
    ].join('، ');
  }
}
