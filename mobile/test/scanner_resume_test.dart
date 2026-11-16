import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_van/screens/barcode_scanner.dart';
import 'package:picpos_van/screens/pairing_scan_view.dart';

import 'scanner_resume_cases.dart';

Future<void> _pump(WidgetTester tester, Widget page, Locale locale, double textScale) async {
  tester.view.physicalSize = const Size(411, 891);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    locale: locale,
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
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
    label: 'van pairing camera',
    open: (tester, {required locale, required textScale}) => _pump(tester, const PairingScanPage(), locale, textScale),
    problem: find.byKey(const Key('scan.error')),
    retry: find.byKey(const Key('scan.retry')),
  );
  scannerResumeCases(
    label: 'van item barcode camera',
    open: (tester, {required locale, required textScale}) => _pump(tester, const CameraScanPage(), locale, textScale),
    problem: find.byKey(const Key('scan.error')),
    retry: find.byKey(const Key('scan.retry')),
  );
}
