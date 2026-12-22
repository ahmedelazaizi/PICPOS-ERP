import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_steps.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';
import 'package:picpos_erp/presentation/screens/first_run/steps/step_review.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_summary.dart';

import 'first_run_test_kit.dart';

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  for (final width in [1099.0, 1100.0]) {
    testWidgets('بطاقات المراجعة عند عرض $width', (tester) async {
      useLocale(english: true);
      final h = FirstRunHarness(settings: MemorySettings());
      await h.pump(tester, size: Size(width, 1000));
      await fillStandaloneUntilReview(tester);

      final summaries = find.byType(FirstRunSummarySection);
      expect(summaries, findsNWidgets(3));
      final first = tester.getRect(summaries.at(0));
      final second = tester.getRect(summaries.at(1));
      if (width >= 1100) {
        expect((first.top - second.top).abs(), lessThan(2));
      } else {
        expect(second.top, greaterThanOrEqualTo(first.bottom));
      }

      await tapKey(tester, 'first_run_edit_company');
      expect(
        h.container.read(firstRunControllerProvider).draft.currentStep,
        FirstRunStep.company,
      );
      await h.teardown(tester);
    });
  }
}
