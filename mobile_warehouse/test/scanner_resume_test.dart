import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_ui/picpos_ui.dart';
import 'package:picpos_warehouse/scan/camera_scan_view.dart';
import 'scanner_resume_cases.dart';

Future<void> _pump(WidgetTester tester, Widget page, Locale locale, double textScale) async {
  tester.view.physicalSize = const Size(411, 891);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(PicPosMaterialApp(
    settings: PicPosAppSettings(locale: locale),
    title: (l) => 'PicPos',
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: page,
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  scannerResumeCases(
    label: 'warehouse pairing camera (QR)',
    open: (tester, {required locale, required textScale}) => _pump(tester, const CameraScanPage(qrOnly: true), locale, textScale),
    problem: find.byKey(const Key('scan.error')),
    retry: find.byKey(const Key('scan.retry')),
  );
  scannerResumeCases(
    label: 'warehouse item camera',
    open: (tester, {required locale, required textScale}) => _pump(tester, const CameraScanPage(), locale, textScale),
    problem: find.byKey(const Key('scan.error')),
    retry: find.byKey(const Key('scan.retry')),
  );
}