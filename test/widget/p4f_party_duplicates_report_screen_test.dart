// Read-only duplicate-names report screen (P4-و). Screenshots go to
// D:\qa\screens\p4f only when P4F_SNAPSHOTS=1.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_theme.dart';
import 'package:picpos_erp/data/providers/party_duplicates_report_provider.dart';
import 'package:picpos_erp/domain/models/party_duplicates_report.dart';
import 'package:picpos_erp/domain/models/party_name_match.dart';
import 'package:picpos_erp/presentation/reports_picpos/screens/party_duplicates_report_picpos_screen.dart';

import '../helpers/screenshot_fonts.dart';

final bool _kSnapshots = Platform.environment['P4F_SNAPSHOTS'] == '1';
const _kShotDir = r'D:\qa\screens\p4f';
final _shotKey = GlobalKey();

PartyNameMatch _p(int id, String name, String code, double bal,
        {bool customer = true, bool supplier = false}) =>
    PartyNameMatch(id: id, name: name, isCustomer: customer,
        isSupplier: supplier, accountCode: code, balance: bal, phone: null);

PartyDuplicatesReport _report() => buildPartyDuplicatesReport([
      _p(1, 'أحمد', '1121-00001', 100),
      _p(2, 'احمد', '2111-00001', -50, customer: false, supplier: true),
      _p(3, 'شركة النور', '1121-00002', 0, supplier: true),
      _p(4, 'منفرد', '1121-00003', 5),
    ]);

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_kSnapshots) return;
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_kShotDir\\$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(loadScreenshotFonts);

  Future<void> open(WidgetTester tester, PartyDuplicatesReport report,
      {double width = 1366, double height = 800}) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(RepaintBoundary(
      key: _shotKey,
      child: ProviderScope(
        overrides: [
          partyDuplicatesReportProvider.overrideWith((ref) async => report),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          builder: (context, child) =>
              Directionality(textDirection: TextDirection.rtl, child: child!),
          home: const PartyDuplicatesReportPicposScreen(),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('groups tab lists matching names with account and balance',
      (tester) async {
    await open(tester, _report());
    expect(find.text('1121-00001'), findsOneWidget);
    expect(find.text('2111-00001'), findsOneWidget);
    expect(find.text('100.000'), findsOneWidget);
    expect(find.text('-50.000'), findsOneWidget);
    expect(find.text('منفرد'), findsNothing);
    expect(find.text('شركة النور'), findsNothing,
        reason: 'dual parties are in their own tab');
    await _snap(tester, '04_duplicates_report_1366');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('dual tab lists existing dual parties, read-only',
      (tester) async {
    await open(tester, _report());
    await tester.tap(find.textContaining('أطراف عميل ومورد').first);
    await tester.pumpAndSettle();
    expect(find.text('شركة النور'), findsOneWidget);
    expect(find.text('1121-00002'), findsOneWidget);
    expect(find.byType(ElevatedButton), findsNothing);
    expect(find.byType(IconButton), findsNothing);
    await _snap(tester, '05_duplicates_report_dual_1366');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('1920 width snapshot', (tester) async {
    await open(tester, _report(), width: 1920, height: 900);
    await _snap(tester, '06_duplicates_report_1920');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('empty report shows empty states', (tester) async {
    await open(tester, buildPartyDuplicatesReport(const []));
    expect(find.text('لا توجد أسماء متطابقة'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
