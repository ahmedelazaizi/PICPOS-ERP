import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf/pdf.dart' show PdfPageFormat;

import '../../../domain/reporting/report_value_format.dart';
import '../../../domain/reporting/reporting.dart';
import '../../generators/base_generator.dart';
import 'report_csv.dart';
import 'report_pdf.dart';
import 'report_sheet.dart';
import 'report_xlsx.dart';

/// ورق PDF. اتجاه فارغ = اتجاه التقرير نفسه.
class ReportPageSetup {
  const ReportPageSetup({this.paper = ReportPaper.a4, this.landscape});

  final ReportPaper paper;
  final bool? landscape;

  PdfPageFormat formatFor(ReportSheet sheet) =>
      paper.format(landscape: landscape ?? sheet.landscape);
}

/// بايتات الملف. الكتابة في عزل مستقل: ملف بآلاف الصفوف لا يوقف البيع على
/// الجهاز نفسه.
Future<Uint8List> buildReportFile(
  ReportSheet sheet,
  ReportFileFormat format, {
  ReportPageSetup page = const ReportPageSetup(),
}) async {
  switch (format) {
    case ReportFileFormat.csv:
      return _inIsolate(() => encodeReportCsv(sheet));
    case ReportFileFormat.xlsx:
      return _inIsolate(() => encodeReportXlsx(sheet));
    case ReportFileFormat.pdf:
      return _pdf(sheet, page.formatFor(sheet));
  }
}

Future<Uint8List> _pdf(ReportSheet sheet, PdfPageFormat format) async {
  final fonts = await BaseGenerator.loadFontBytes();
  return _inIsolate(() => encodeReportPdf(sheet, format, fonts));
}

Future<Uint8List> _inIsolate(FutureOr<Uint8List> Function() write) =>
    Isolate.run(write, debugName: 'report_file');

/// اسم ملف صالح على ويندوز: العنوان والفترة، وبلا محارف محجوزة.
String reportFileName(
  ReportDefinition definition,
  ReportRequest request,
  ReportFileFormat format, {
  String? title,
}) {
  final period = request.period, asOf = request.asOf;
  final dates = [
    if (period != null) ...{
      ReportValueFormat.day(period.from),
      ReportValueFormat.day(period.to),
    },
    if (asOf != null) ReportValueFormat.day(asOf),
  ].join('_');
  final name = (title ?? definition.title())
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '${[name, if (dates.isNotEmpty) dates].join(' ')}.${format.extension}';
}
