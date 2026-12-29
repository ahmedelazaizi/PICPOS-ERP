import '../../../core/i18n/tr.dart';
import '../report_access.dart';
import '../report_contract.dart';
import '../report_registry.dart';
import '../report_request.dart';
import '../report_view_config.dart';

/// مصدر معتمد يبني منه المصمم تقريراً مخصصاً.
///
/// صلاحياته وزمنه وفلاتره من تقرير قائم على المصدر نفسه [templateId]: لا يفتح
/// المصمم بيانات لا يفتحها ذلك التقرير. ومعرّف التقرير المخصص هو معرّف مصدره،
/// وبه يُحفظ في `report_views.report_key`.
class CustomReportSource {
  const CustomReportSource(
    this.datasetId,
    this.templateId,
    this.label, {
    this.without = const {},
  });

  final String datasetId;
  final String templateId;
  final ReportLabel label;

  /// حقول لا قيمة لها خارج تقاريرها الجاهزة، فلا يعرضها المصمم.
  final Set<String> without;
}

/// مصادر المصمم. المحاسبة ليست منها: قوائمها ومطابقاتها لا تصح إلا كاملة.
List<CustomReportSource> customReportSources() => [
  CustomReportSource(
      'sales_documents', 'sales_main', () => tr('فواتير المبيعات والمرتجعات'),
      without: const {'last_sale_date', 'customer_segment', 'rfm_score'}),
  CustomReportSource(
      'sales_lines', 'sales_by_item', () => tr('أصناف فواتير المبيعات')),
  CustomReportSource(
      'sales_payments', 'sales_by_payment', () => tr('دفعات المبيعات')),
  CustomReportSource('purchase_documents', 'purch_main',
      () => tr('فواتير المشتريات والمرتجعات')),
  CustomReportSource(
      'purchase_lines', 'purchases_by_item', () => tr('أصناف فواتير المشتريات')),
  CustomReportSource('stock_balances', 'inv_current', () => tr('أرصدة المخزون')),
  CustomReportSource('stock_movements', 'inv_movement', () => tr('حركة الأصناف')),
  CustomReportSource('cash_movements', 'cb_treasury', () => tr('حركة الصناديق')),
  CustomReportSource('expenses', 'cb_expenses', () => tr('المصروفات')),
  CustomReportSource('shifts', 'cb_shifts', () => tr('الورديات')),
];

/// التعريف الأساس لتقارير [source]: تفصيلي بأعمدة نموذجه، وبكل فلاتر مصدره.
ReportDefinition customReportBase(
  CustomReportSource source,
  ReportDefinition template,
  ReportDataset dataset,
) =>
    ReportDefinition(
      id: dataset.id,
      isCustom: true,
      section: template.section,
      datasetId: dataset.id,
      title: () => tr('تقرير مخصص: {source}', {'source': source.label()}),
      subtitle: template.subtitle,
      timing: template.timing,
      columns: [
        for (final id in template.columns)
          if (!source.without.contains(id)) id,
      ],
      measures: template.measures,
      sort: template.sort,
      filters: [
        ...template.filters,
        for (final id in dataset.filterIds)
          if (!template.filters.contains(id)) id,
      ],
      permissions: template.permissions,
      defaultPeriod: template.defaultPeriod,
      availability: template.availability,
      orientation: template.orientation,
    );

/// ما يعرضه المصمم من مصدر واحد لمستخدم بعينه. ما لا يراه المستخدم غائب، لا
/// معطَّل.
class CustomReportChoices {
  CustomReportChoices._(this.source, this.base, this.fields, this.measures);

  static List<CustomReportChoices> of(
    ReportRegistry registry,
    ReportAccess access,
    ReportEnvironment environment,
  ) =>
      [
        for (final source in customReportSources())
          if (registry.report(source.datasetId) case final base?
              when environment.allows(base) && access.canOpen(base))
            _of(registry, access, source, base),
      ];

  static CustomReportChoices _of(
    ReportRegistry registry,
    ReportAccess access,
    CustomReportSource source,
    ReportDefinition base,
  ) {
    final dataset = registry.dataset(source.datasetId)!;
    return CustomReportChoices._(source, base, [
      for (final id in dataset.fieldIds)
        if (!source.without.contains(id)) registry.field(id)!,
    ], [
      for (final id in dataset.measureIds)
        if (registry.measure(id) case final m?
            when m.aggregation != ReportAggregation.rowOnly && access.canSee(m))
          m,
    ]);
  }

  final CustomReportSource source;
  final ReportDefinition base;

  /// أعمدة التقرير التفصيلي.
  final List<ReportField> fields;
  final List<ReportMeasure> measures;

  /// ما يصح أن يكون لكل قيمة منه صف واحد.
  late final List<ReportField> dimensions = [
    for (final f in fields)
      if (f.type == ReportFieldType.entity ||
          f.type == ReportFieldType.choice ||
          f.type == ReportFieldType.date ||
          f.type == ReportFieldType.month)
        f,
  ];
}

/// تعريف تقرير مخصص بشكله المحفوظ في [config]: صفوفه وأعمدته ومقاييسه.
///
/// ما لم يعد في المصدر يسقط هنا؛ وما لا يراه المستخدم يُسقطه الجدول.
ReportDefinition shapeCustomReport(
  ReportRegistry registry,
  ReportDefinition base,
  ReportViewConfig config,
) {
  final dataset = registry.dataset(base.datasetId)!;
  final rows = [
    for (final id in config.rows)
      if (dataset.fieldIds.contains(id)) id,
  ];
  final shown = [
    for (final id in config.order)
      if (!config.hidden.contains(id)) id,
  ];
  final measures = [
    for (final id in shown)
      if (dataset.measureIds.contains(id)) id,
  ];
  final columns = rows.isNotEmpty
      ? rows
      : [
          for (final id in shown)
            if (dataset.fieldIds.contains(id)) id,
        ];
  return ReportDefinition(
    id: base.id,
    isCustom: true,
    section: base.section,
    datasetId: base.datasetId,
    title: base.title,
    subtitle: base.subtitle,
    timing: base.timing,
    columns: columns.isEmpty && measures.isEmpty ? base.columns : columns,
    measures: measures,
    groupBy: rows,
    sort: [
      for (final s in config.sort)
        if (columns.contains(s.id) || measures.contains(s.id)) s,
    ],
    filters: base.filters,
    permissions: base.permissions,
    defaultPeriod: base.defaultPeriod,
    availability: base.availability,
    orientation: base.orientation,
  );
}

/// الطلب الذي ينتج عن [config] كما كُتب، ليفحصه المسجّل قبل الحفظ. لا يُسقط
/// شيئاً: عمود مجهول أو محجوب أو مقياس يتكرر يظهر سبباً للرفض.
ReportRequest customReportRequest(
  ReportRegistry registry,
  ReportDefinition base,
  ReportViewConfig config,
  DateTime now,
) {
  final initial = ReportRequest.initial(base, now);
  final shown = [
    for (final id in config.order)
      if (!config.hidden.contains(id)) id,
  ];
  return ReportRequest(
    reportId: base.id,
    period: initial.period,
    asOf: initial.asOf,
    filters: config.filters,
    columns: [
      for (final id in shown)
        if (registry.measure(id) == null) id,
    ],
    measures: [
      for (final id in shown)
        if (registry.measure(id) != null) id,
    ],
    groupBy: config.rows.isEmpty ? null : config.rows,
    sort: config.sort,
    subtotalBy: [?config.groupBy],
  );
}
