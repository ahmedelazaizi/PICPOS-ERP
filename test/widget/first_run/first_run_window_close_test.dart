// DEFECT-089: native close events must reach the first-run screen.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_draft_store.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_providers.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_window_close.dart';
import 'package:picpos_erp/presentation/screens/setup_wizard/setup_finish_runner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:window_manager/window_manager.dart';

import 'first_run_test_kit.dart';

class _CloseHarness extends FirstRunHarness {
  final finishGate = Completer<SetupRunResult>();
  int exits = 0;
  bool failShutdown = false;
  String? savedAtExit;

  @override
  List<Override> get overrides => [
    ...super.overrides,
    firstRunExitProvider.overrideWithValue(() async {
      exits++;
      savedAtExit = settings.values[FirstRunDraftStore.draftKey];
      if (failShutdown) throw StateError('database close failed');
    }),
    firstRunFinisherProvider.overrideWithValue(
      (draft, secrets, persistence, {onStage}) => finishGate.future,
    ),
  ];
}

void closeWindow() {
  for (final listener in windowManager.listeners) {
    listener.onWindowClose();
  }
}

void main() {
  setUpAll(loadEnglishCatalog);
  setUp(() => useLocale(english: false));

  testWidgets(
    'DEFECT-089 WM_CLOSE asks confirmation and cancellation keeps setup open',
    (tester) async {
      final harness = FirstRunHarness();
      await harness.pump(tester);
      for (final listener in windowManager.listeners) {
        listener.onWindowClose();
      }
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('تأكيد'), findsOneWidget);
      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byKey(const Key('first_run_next')), findsOneWidget);
      await harness.teardown(tester);
    },
  );

  testWidgets(
    'DEFECT-089 confirmed repeated close saves latest draft then exits once',
    (tester) async {
      final harness = _CloseHarness();
      await harness.pump(tester);
      harness.container
          .read(firstRunControllerProvider.notifier)
          .update((draft) => draft.copyWith(companyName: 'آخر تعديل'));
      closeWindow();
      closeWindow();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      expect(harness.exits, 1);
      expect(harness.savedAtExit, contains('آخر تعديل'));
      await harness.teardown(tester);
      expect(windowManager.listeners, isEmpty);
    },
  );

  for (final finishThrows in [false, true]) {
    testWidgets(
      'DEFECT-089 close waits for setup to settle (throws=$finishThrows)',
      (tester) async {
        final harness = _CloseHarness();
        await harness.pump(tester);
        await fillStandaloneUntilReview(tester);
        await tapKey(tester, 'first_run_finish');
        closeWindow();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('إغلاق'));
        await tester.pump();
        expect(harness.exits, 0);
        expect(harness.container.read(firstRunControllerProvider).busy, isTrue);
        if (finishThrows) {
          harness.finishGate.completeError(
            StateError('setup persistence failed'),
          );
        } else {
          harness.finishGate.complete(const SetupRunResult(ok: true));
        }
        await tester.pumpAndSettle();
        expect(harness.exits, 1);
        expect(
          harness.container.read(firstRunControllerProvider).busy,
          isFalse,
        );
        expect(harness.savedAtExit, finishThrows ? isNotEmpty : isEmpty);
        await harness.teardown(tester);
      },
    );
  }

  testWidgets(
    'DEFECT-089 failed database shutdown never resumes editable setup',
    (tester) async {
      final harness = _CloseHarness()..failShutdown = true;
      await harness.pump(tester);
      closeWindow();
      await tester.pumpAndSettle();
      await tester.tap(find.text('إغلاق'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'تعذّر الإغلاق النظيف. اترك البرنامج مفتوحاً وتواصل مع الدعم.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<AbsorbPointer>(
              find
                  .descendant(
                    of: find.byType(FirstRunWindowClose),
                    matching: find.byType(AbsorbPointer),
                  )
                  .first,
            )
            .absorbing,
        isTrue,
      );
      await harness.teardown(tester);
    },
  );
}
