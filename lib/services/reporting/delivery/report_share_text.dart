import '../../../core/i18n/tr.dart';
import '../../../domain/reporting/report_value_format.dart';
import '../../../domain/reporting/reporting.dart';

/// ملخص التقرير لنص البريد ورسالة واتساب: اسمه وفترته ومؤشراته كما أعادها
/// المحرك، فلا رقم محجوب فيه.
String reportShareSummary({
  required ReportRegistry registry,
  required ReportDefinition definition,
  required ReportRequest request,
  required ReportExportData data,
  String note = '',
}) {
  String two(int v) => v.toString().padLeft(2, '0');
  String day(DateTime d) => '${two(d.day)}-${two(d.month)}-${d.year}';
  final result = data.result;
  final format = ReportValueFormat(decimalPlaces: result.decimalPlaces);
  return [
    if (note.trim().isNotEmpty) ...[note.trim(), ''],
    if (data.company.name.isNotEmpty) data.company.name,
    definition.title(),
    if (request.period case final p?)
      '${tr('الفترة')}: ${day(p.from)} – ${day(p.to)}',
    if (request.asOf case final d?) '${tr('حتى تاريخ')}: ${day(d)}',
    if (data.branches case final names?)
      '${tr('الفرع')}: ${names.join('، ')}',
    for (final id in definition.kpis)
      if (result.kpis[id] case final value?)
        '${registry.measure(id)!.label()}: '
            '${format.measure(registry.measure(id)!, value)}'
            '${registry.measure(id)!.type == ReportValueType.money ? ' ${result.currencyCode}' : ''}',
  ].join('\n');
}

String reportShareSubject(ReportDefinition definition, ReportExportData data) =>
    [
      definition.title(),
      if (data.company.name.isNotEmpty) data.company.name,
    ].join(' — ');
