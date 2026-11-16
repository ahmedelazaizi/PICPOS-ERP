import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'fake_scanner_platform.dart';

/// DEFECT-079: a camera screen that shows a denied / unavailable state must
/// start the camera when the app comes back after the permission was granted,
/// and offer a visible retry. [open] pumps the real screen on a phone surface.
void scannerResumeCases({
  required String label,
  required Future<void> Function(WidgetTester tester, {required Locale locale, required double textScale}) open,
  required Finder problem,
  required Finder retry,
}) {
  group('$label: camera recovers without restarting the app', () {
    testWidgets('permission granted in settings + resume -> problem gone, start called once more', (tester) async {
      final fake = installFakeScanner()..failWith = MobileScannerErrorCode.permissionDenied;
      await open(tester, locale: const Locale('ar'), textScale: 1);
      expect(problem, findsOneWidget);
      expect(retry, findsOneWidget);
      expect(find.byKey(const Key('fake.camera')), findsNothing);
      expect(fake.startCalls, 1);

      fake.failWith = null; // the owner granted the camera
      backgroundThenResume(tester);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(fake.startCalls, 2);
      expect(problem, findsNothing);
      expect(retry, findsNothing);
      expect(find.byKey(const Key('fake.camera')), findsOneWidget);
    });

    testWidgets('further resumes after recovery do not start the camera again', (tester) async {
      final fake = installFakeScanner()..failWith = MobileScannerErrorCode.permissionDenied;
      await open(tester, locale: const Locale('en'), textScale: 1);
      fake.failWith = null;
      backgroundThenResume(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(fake.startCalls, 2);
      backgroundThenResume(tester);
      backgroundThenResume(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(fake.startCalls, 2);
      expect(problem, findsNothing);
    });

    testWidgets('a healthy camera is not started again by a resume and shows no retry', (tester) async {
      final fake = installFakeScanner();
      await open(tester, locale: const Locale('ar'), textScale: 1);
      expect(fake.startCalls, 1);
      backgroundThenResume(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(fake.startCalls, 1);
      expect(problem, findsNothing);
      expect(retry, findsNothing);
      expect(find.byKey(const Key('fake.camera')), findsOneWidget);
    });

    testWidgets('rapid resumes while a start is running start only once', (tester) async {
      final fake = installFakeScanner()..failWith = MobileScannerErrorCode.permissionDenied;
      await open(tester, locale: const Locale('ar'), textScale: 1);
      fake.failWith = null;
      fake.holdStart = Completer<void>();
      backgroundThenResume(tester);
      backgroundThenResume(tester);
      backgroundThenResume(tester);
      await tester.pump();
      expect(fake.startCalls, 2);
      fake.holdStart!.complete();
      await tester.pump(const Duration(milliseconds: 50));
      expect(fake.startCalls, 2);
      expect(problem, findsNothing);
    });

    testWidgets('retry button: still denied stays denied; once granted it starts the camera', (tester) async {
      final fake = installFakeScanner()..failWith = MobileScannerErrorCode.permissionDenied;
      await open(tester, locale: const Locale('en'), textScale: 1);
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pump(const Duration(milliseconds: 50));
      expect(fake.startCalls, 2);
      expect(problem, findsOneWidget);

      fake.failWith = null;
      await tester.tap(retry);
      await tester.pump(const Duration(milliseconds: 50));
      expect(fake.startCalls, 3);
      expect(problem, findsNothing);
      expect(find.byKey(const Key('fake.camera')), findsOneWidget);
    });

    testWidgets('no camera (unavailable) stays unavailable after a resume and keeps the retry', (tester) async {
      final fake = installFakeScanner()..failWith = MobileScannerErrorCode.unsupported;
      await open(tester, locale: const Locale('ar'), textScale: 1);
      backgroundThenResume(tester);
      await tester.pump(const Duration(milliseconds: 50));
      expect(fake.startCalls, 2);
      expect(problem, findsOneWidget);
      expect(retry, findsOneWidget);
      expect(find.byKey(const Key('fake.camera')), findsNothing);
    });

    for (final locale in const [Locale('ar'), Locale('en')]) {
      for (final scale in const [0.85, 1.0, 1.3]) {
        testWidgets('error state fits (${locale.languageCode}, font x$scale) with the retry visible', (tester) async {
          installFakeScanner().failWith = MobileScannerErrorCode.permissionDenied;
          await open(tester, locale: locale, textScale: scale);
          expect(tester.takeException(), isNull);
          expect(problem, findsOneWidget);
          expect(retry, findsOneWidget);
          final dir = Directionality.of(tester.element(problem));
          expect(dir, locale.languageCode == 'ar' ? TextDirection.rtl : TextDirection.ltr);
          final r = tester.getRect(retry);
          final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
          expect(r.left >= 0 && r.right <= screen.width && r.top >= 0 && r.bottom <= screen.height, isTrue);
        });
      }
    }
  });
}