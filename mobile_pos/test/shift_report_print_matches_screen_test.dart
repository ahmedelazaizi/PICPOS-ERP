import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_api_client/testing.dart';
import 'package:picpos_pos/l10n/strings.dart';
import 'package:picpos_pos/screens/shift_report_page.dart';

void main() {
  testWidgets('real close response drives complete screen and print model', (
    tester,
  ) async {
    final response =
        jsonDecode(
              File(
                'test/fixtures/shift_close_response.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    final transport = FakeTransport(
      TransportKind.lan,
      handler: (_) => ApiResponse(200, jsonEncode(response)),
    );
    final client = M1PosApiClient(
      transport: transport,
      headers: const ApiHeaderBuilder(appVersion: 'test'),
      credentials: const ApiCredentials(
        deviceId: 'fixture-device',
        deviceToken: 'fixture-token',
        sessionToken: 'fixture-session',
      ),
    );
    final closed = await client.closeShift(
      shiftGlobalId: 'shift-fixture-1',
      actualCash: 12.5,
      idempotencyKey: 'shift-close-fixture',
    );
    final openingShift = M1PosShift.fromJson({
      'globalId': 'shift-fixture-1',
      'shiftNumber': 1,
      'status': 'open',
      'startTime': '2026-11-07T08:00:00.000Z',
      'openingBalance': 10,
      'branchId': 4,
      'salesCount': 1,
      'totalSales': 2.5,
    });
    final report = ShiftReportData.fromCloseResponse(
      fields: closed.fields,
      openingShift: openingShift,
      labels: const {
        'number': 'رقم الوردية',
        'opening': 'النقد الافتتاحي',
        'salesCount': 'عدد المبيعات',
        'salesTotal': 'إجمالي المبيعات',
        'expected': 'النقد المتوقع',
        'counted': 'النقد المعدود',
        'variance': 'الفرق',
        'reason': 'السبب',
        'notes': 'ملاحظة',
        'opened': 'وقت الفتح',
        'closed': 'وقت الإغلاق',
        'cashier': 'الكاشير',
        'branch': 'الفرع',
      },
    );

    expect(closed.shift.closingSnapshot?['invoiceCount'], 1);
    expect(report.shiftNumber, '#1');
    expect(report.openingCash, '10.00');
    expect(report.salesCount, '1');
    expect(report.salesTotal, '2.50');
    expect(report.expectedCash, '12.50');
    expect(report.countedCash, '12.50');
    expect(report.variance, '0.00');
    expect(report.openedAt, contains('2026-11-07'));
    expect(report.closedAt, contains('2026-11-07'));
    expect(report.cashier, 'Cashier One');
    expect(report.branch, '4');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ShiftReportPage(report: report)),
      ),
    );
    for (final (label, value) in report.lines) {
      expect(find.text('$label: $value'), findsOneWidget);
    }
    expect(find.textContaining('—'), findsNothing);
    // The PDF builder iterates this exact ordered data model.
    expect(report.lines.map((line) => line.$2), [
      '#1',
      '10.00',
      '1',
      '2.50',
      '12.50',
      '12.50',
      '0.00',
      '',
      '',
      report.openedAt,
      report.closedAt,
      'Cashier One',
      '4',
    ]);
    expect(report.lines.map((line) => line.$1), [
      'رقم الوردية',
      'النقد الافتتاحي',
      'عدد المبيعات',
      'إجمالي المبيعات',
      'النقد المتوقع',
      'النقد المعدود',
      'الفرق',
      'السبب',
      'ملاحظة',
      'وقت الفتح',
      'وقت الإغلاق',
      'الكاشير',
      'الفرع',
    ]);
    final pdfBytes = await buildShiftReportPdf(
      report,
      title: 'إيصال إغلاق الوردية',
      isArabic: true,
    );
    final pdfContents = latin1.decode(pdfBytes);
    expect(pdfContents, contains('NotoNaskhArabic'));
    expect(pdfContents, contains('/FontDescriptor'));
  });

  testWidgets('print/share label follows the selected locale', (tester) async {
    const report = ShiftReportData(
      shiftNumber: '#1',
      openingCash: '10.00',
      salesCount: '1',
      salesTotal: '2.50',
      expectedCash: '12.50',
      countedCash: '12.50',
      variance: '0.00',
      reason: '',
      notes: '',
      openedAt: '08:00',
      closedAt: '16:00',
      cashier: 'Cashier',
      branch: 'Main',
      labels: {
        'number': 'Number',
        'opening': 'Opening',
        'salesCount': 'Count',
        'salesTotal': 'Sales',
        'expected': 'Expected',
        'counted': 'Counted',
        'variance': 'Variance',
        'reason': 'Reason',
        'notes': 'Notes',
        'opened': 'Opened',
        'closed': 'Closed',
        'cashier': 'Cashier',
        'branch': 'Branch',
      },
    );
    Widget localized(Locale locale) => MaterialApp(
      home: Builder(
        builder: (context) => Localizations.override(
          context: context,
          locale: locale,
          child: Scaffold(body: ShiftReportPage(report: report)),
        ),
      ),
    );
    await tester.pumpWidget(localized(const Locale('ar')));
    expect(find.text('طباعة / مشاركة'), findsOneWidget);
    await tester.pumpWidget(localized(const Locale('en')));
    expect(find.text('Print / Share'), findsOneWidget);
    expect(S.table.entries['shiftPrintShare'], (
      'طباعة / مشاركة',
      'Print / Share',
    ));
    expect(S.table.entries['shiftReceipt'], (
      'إيصال إغلاق الوردية',
      'Shift closing receipt',
    ));
  });
}
