import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../l10n/strings.dart';

class ShiftReportData {
  const ShiftReportData({
    required this.shiftNumber,
    required this.openingCash,
    required this.salesCount,
    required this.salesTotal,
    required this.expectedCash,
    required this.countedCash,
    required this.variance,
    required this.reason,
    required this.notes,
    required this.openedAt,
    required this.closedAt,
    required this.cashier,
    required this.branch,
    required this.labels,
    this.bankTotal = '—',
    this.clickTotal = '—',
    this.creditTotal = '—',
  });

  final String shiftNumber;
  final String openingCash;
  final String salesCount;
  final String salesTotal;
  final String bankTotal, clickTotal, creditTotal;
  final String expectedCash;
  final String countedCash;
  final String variance;
  final String reason;
  final String notes;
  final String openedAt;
  final String closedAt;
  final String cashier;
  final String branch;
  final Map<String, String> labels;

  factory ShiftReportData.fromCloseResponse({
    required Map<String, Object?> fields,
    required M1PosShift openingShift,
    required Map<String, String> labels,
  }) {
    final shift = M1PosShift.fromJson({
      ...fields,
      'globalId': fields['shiftGlobalId'] ?? openingShift.globalId,
      'startTime': openingShift.startTime?.toIso8601String(),
      'openingBalance': openingShift.openingBalance,
      'branchId': openingShift.branchId,
    });
    final snapshot = shift.closingSnapshot ?? const <String, Object?>{};
    String money(Object? value) {
      final amount = value is num
          ? value.toDouble()
          : double.tryParse('$value');
      return amount?.toStringAsFixed(2) ?? '—';
    }

    String time(DateTime? value) => value?.toLocal().toString() ?? '—';
    return ShiftReportData(
      shiftNumber: '#${shift.shiftNumber ?? '—'}',
      openingCash: money(snapshot['openingBalance'] ?? shift.openingBalance),
      salesCount: '${snapshot['invoiceCount'] ?? shift.salesCount ?? '—'}',
      salesTotal: money(snapshot['totalSales'] ?? shift.totalSales),
      bankTotal: money(snapshot['systemCard']),
      clickTotal: money(snapshot['systemClick']),
      creditTotal: money(snapshot['creditSales']),
      expectedCash: money(snapshot['systemCash'] ?? shift.expectedCash),
      countedCash: money(snapshot['actualCash'] ?? shift.actualCash),
      variance: money(snapshot['cashVariance'] ?? shift.variance),
      reason: '${fields['reason'] ?? ''}',
      notes: '${fields['notes'] ?? ''}',
      openedAt: time(openingShift.startTime),
      closedAt: time(
        DateTime.tryParse('${snapshot['closedAt'] ?? ''}') ?? shift.endTime,
      ),
      cashier: '${snapshot['employeeName'] ?? ''}',
      branch: '${fields['branchName'] ?? openingShift.branchId ?? ''}',
      labels: labels,
    );
  }

  List<(String, String)> get lines => [
    (labels['number']!, shiftNumber),
    (labels['opening']!, openingCash),
    (labels['salesCount']!, salesCount),
    (labels['salesTotal']!, salesTotal),
    (labels['expected']!, expectedCash),
    if (labels['bank'] != null) (labels['bank']!, bankTotal),
    if (labels['click'] != null) (labels['click']!, clickTotal),
    if (labels['credit'] != null) (labels['credit']!, creditTotal),
    (labels['counted']!, countedCash),
    (labels['variance']!, variance),
    (labels['reason']!, reason),
    (labels['notes']!, notes),
    (labels['opened']!, openedAt),
    (labels['closed']!, closedAt),
    (labels['cashier']!, cashier),
    (labels['branch']!, branch),
  ];
}

Future<Uint8List> buildShiftReportPdf(
  ShiftReportData report, {
  required String title,
  required bool isArabic,
}) => buildLinesPdf(report.lines, title: title, isArabic: isArabic);

/// A one-page PDF of label : value rows (shift report, sale receipt).
Future<Uint8List> buildLinesPdf(
  List<(String, String)> lines, {
  required String title,
  required bool isArabic,
}) async {
  final arabicRegular = pw.Font.ttf(
    await rootBundle.load('assets/fonts/NotoNaskhArabic-Regular.ttf'),
  );
  final arabicBold = pw.Font.ttf(
    await rootBundle.load('assets/fonts/NotoNaskhArabic-Bold.ttf'),
  );
  final direction = isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr;
  final theme = pw.ThemeData.withFont(
    base: arabicRegular,
    bold: arabicBold,
    fontFallback: [arabicRegular],
  );
  final document = pw.Document();
  document.addPage(
    pw.Page(
      theme: theme,
      textDirection: direction,
      build: (_) => pw.Directionality(
        textDirection: direction,
        child: pw.Column(
          crossAxisAlignment: isArabic
              ? pw.CrossAxisAlignment.end
              : pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              title,
              textDirection: direction,
              style: pw.TextStyle(fontSize: 20),
            ),
            pw.SizedBox(height: 16),
            for (final (label, value) in lines)
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 6),
                child: pw.Row(
                  children: [
                    pw.Expanded(child: pw.Text(label, textDirection: direction)),
                    pw.Expanded(flex: 2, child: pw.Text(value, textDirection: direction)),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
  return document.save();
}

class ShiftReportPage extends StatelessWidget {
  const ShiftReportPage({super.key, required this.report});
  final ShiftReportData report;

  Future<void> _printOrShare(BuildContext context) async {
    final t = S.of(context);
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bytes = await buildShiftReportPdf(
      report,
      title: t('shiftReceipt'),
      isArabic: isArabic,
    );
    await Printing.layoutPdf(onLayout: (_) async => bytes);
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in report.lines) Text('$label: $value'),
        FilledButton.icon(
          onPressed: () => _printOrShare(context),
          icon: const Icon(Icons.print),
          label: Text(t('shiftPrintShare')),
        ),
      ],
    );
  }
}
