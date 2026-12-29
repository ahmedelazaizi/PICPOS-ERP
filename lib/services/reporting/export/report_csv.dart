import 'dart:convert';
import 'dart:typed_data';

import '../../../core/utils/csv_cell.dart';
import '../../../domain/reporting/reporting.dart';
import 'report_sheet.dart';

/// رؤوس وصفوف وحدها، ليُستورد الملف كما هو: بلا عنوان ولا إجمالي يُجمع مرتين.
///
/// الأرقام بلا فواصل آلاف، والتاريخ `yyyy-MM-dd`.
Uint8List encodeReportCsv(ReportSheet sheet) {
  final out = StringBuffer('\uFEFF'); // كي يقرأ Excel العربية.
  void line(Iterable<String> cells) =>
      out.write('${cells.map(escapeCsvCell).join(',')}\r\n');
  line([for (final c in sheet.columns) c.label]);
  for (final row in sheet.rows) {
    line([
      for (final (i, value) in row.indexed)
        _cell(sheet, sheet.columns[i], value),
    ]);
  }
  return utf8.encode(out.toString());
}

String _cell(ReportSheet sheet, ReportSheetColumn column, Object? value) {
  if (value is ReportMoment) {
    return value.value.toIso8601String().substring(0, 16).replaceFirst('T', ' ');
  }
  final text = sheet.text(column, value);
  final grouped = value is num && column.measure != ReportValueType.minutes;
  return grouped ? text.replaceAll(',', '') : text;
}
