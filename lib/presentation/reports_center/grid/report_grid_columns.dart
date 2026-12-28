import 'dart:math' as math;

import '../../../domain/reporting/reporting.dart';

/// عمود في جدول النتائج: حقل وصفي أو مقياس.
class ReportGridColumn {
  ReportGridColumn.field(ReportField this.field)
      : measure = null,
        id = field.id;

  ReportGridColumn.measure(ReportMeasure this.measure)
      : field = null,
        id = measure.id;

  final String id;
  final ReportField? field;
  final ReportMeasure? measure;

  bool get isMeasure => measure != null;
  bool get isDocument => field?.type == ReportFieldType.document;
  String get label => measure?.label() ?? field!.label();

  /// هل يصح له إجمالي؟ سعر الوحدة والرصيد الجاري قيمة صفهما وحده.
  bool get hasTotal =>
      measure != null && measure!.aggregation != ReportAggregation.rowOnly;

  /// العرض الطبيعي: ما يتسع لأطول قيمة معتادة ولعنوان العمود.
  double get width => math.max(_valueWidth, label.length * 6.0 + 34);

  static const _longNames = {
    'customer', 'supplier', 'party', 'product', 'material', 'employee', //
    'account', 'asset',
  };

  double get _valueWidth => switch (measure?.type) {
        ReportValueType.money => 104,
        ReportValueType.quantity => 96,
        ReportValueType.count ||
        ReportValueType.percent ||
        ReportValueType.minutes ||
        ReportValueType.days ||
        ReportValueType.times =>
          84,
        null => switch (field!.type) {
            ReportFieldType.document => 112,
            ReportFieldType.date => 100,
            ReportFieldType.dateTime => 142,
            ReportFieldType.month => 84,
            // الأطراف والأصناف أسماء طويلة، والفروع والمستودعات قصيرة.
            ReportFieldType.entity => _longNames.contains(id) ? 148 : 108,
            ReportFieldType.choice => 104,
            ReportFieldType.number => 84,
            ReportFieldType.text => 136,
          },
      };
}

/// الأعمدة التي يحق للمستخدم إظهارها في [definition]: الافتراضية بترتيب
/// التقرير، ثم بقية ما في مصدره.
///
/// التقرير المجمَّع يكتفي بأعمدته الوصفية: عمود خارج مفتاح التجميع لا قيمة
/// واحدة له في الصف.
List<ReportGridColumn> reportGridColumns(
  ReportRegistry registry,
  ReportDefinition definition,
  ReportAccess access,
) {
  final dataset = registry.dataset(definition.datasetId)!;
  final ids = {
    ...definition.columns,
    ...definition.measures,
    if (definition.groupBy.isEmpty) ...dataset.fieldIds,
    for (final id in dataset.measureIds)
      if (registry.measure(id)!.aggregation != ReportAggregation.rowOnly) id,
  };
  return [
    for (final id in ids)
      if (registry.measure(id) case final measure?) ...[
        if (access.canSee(measure)) ReportGridColumn.measure(measure),
      ] else
        ReportGridColumn.field(registry.field(id)!),
  ];
}