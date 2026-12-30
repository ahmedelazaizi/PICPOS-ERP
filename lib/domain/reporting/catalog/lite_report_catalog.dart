import '../../../core/edition/effective_edition.dart';
import '../report_contract.dart';

/// أعمدةُ المحاسبة وفلاترُها: لا تُعرض ولا تُصدَّر ولا تُجدوَل في «لايت».
///
/// تُحذف من التعريف ومصدره معاً، فيسري الحذفُ على الجدول ومنتقي الأعمدة
/// والمصمم والتصدير والبريد والجدولة بلا فحصٍ في كل واحد.
const Set<String> kLiteHiddenReportFields = {
  'cost_center', 'account_code', 'account', 'entry', //
};
const Set<String> kLiteHiddenReportFilters = {'cost_center', 'account'};

List<T> _without<T>(List<T> items, Set<String> hidden, String Function(T) id) =>
    [
      for (final item in items)
        if (!hidden.contains(id(item))) item,
    ];

String _self(String id) => id;

/// مصادر التقارير الظاهرة في «لايت». ومصدرٌ كلُّ تقاريره مخفية (الأستاذ
/// والأصول) يبقى كما هو كي تصح تعريفاته؛ لا يفتحها أحد.
Set<String> _shown(List<ReportDefinition> definitions) => {
      for (final d in definitions)
        if (!d.availability.hiddenInLite) d.datasetId,
    };

List<ReportDataset> liteReportDatasets(
  List<ReportDataset> datasets,
  List<ReportDefinition> definitions,
) {
  final shown = _shown(definitions);
  return [
    for (final d in datasets)
      if (!shown.contains(d.id))
        d
      else
        ReportDataset(
          id: d.id,
          grain: d.grain,
          basis: d.basis,
          fieldIds: _without(d.fieldIds, kLiteHiddenReportFields, _self),
          measureIds: d.measureIds,
          filterIds: _without(d.filterIds, kLiteHiddenReportFilters, _self),
        ),
  ];
}

List<ReportDefinition> liteReportDefinitions(
  List<ReportDefinition> definitions,
) {
  final shown = _shown(definitions);
  return [
    for (final d in definitions)
      if (!shown.contains(d.datasetId)) d else _lite(d),
  ];
}

ReportDefinition _lite(ReportDefinition d) => ReportDefinition(
      id: d.id,
      section: d.section,
      datasetId: d.datasetId,
      title: d.title,
      subtitle: d.subtitle,
      timing: d.timing,
      columns: _without(d.columns, kLiteHiddenReportFields, _self),
      measures: d.measures,
      sort: _without(d.sort, kLiteHiddenReportFields, (s) => s.id),
      filters: _without(d.filters, kLiteHiddenReportFilters, _self),
      permissions: d.permissions,
      groupBy: _without(d.groupBy, kLiteHiddenReportFields, _self),
      kpis: d.kpis,
      requiredFilters: d.requiredFilters,
      defaults: d.defaults,
      locked: d.locked,
      defaultPeriod: d.defaultPeriod,
      defaultComparison: d.defaultComparison,
      availability: d.availability,
      orientation: d.orientation,
      isCustom: d.isCustom,
    );

/// فلاتر محفوظة قبل هذا الإصدار (جدولة أو عرض) بلا ما لم يعد في «لايت»: يُنفَّذ
/// التقرير بدونه بدل أن يُرفض كله.
Map<String, V> editionReportFilters<V>(Map<String, V> saved) =>
    !EffectiveEdition.isLite
        ? saved
        : {
            for (final MapEntry(:key, :value) in saved.entries)
              if (!kLiteHiddenReportFilters.contains(key)) key: value,
          };