// J7 — shift close: one cash sale (pulse 1), then the cashier closing dialog,
// cash counted, close => exactly ONE additional drawer pulse (trigger: shiftClose).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/pos_flow.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J7 shift close => cash counted => one pulse', (tester) async {
    await runJourney(tester, 'J7', openShift: true, (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 3));
      await scanCode(tester, env, '6290000000011'); // 3.500
      await pressPay(tester, env);
      await completePayment(tester, env, 'cash');
      await env.pumpFor(tester, const Duration(seconds: 2));
      expect(env.pulses.length, 1, reason: 'the cash sale pulsed once');
      final before = env.pulses.length;

      await tapTextAbove(tester, env, 'إغلاق الوردية', 150);
      await env.shot(tester, 'closing_dialog');
      await env.dumpTexts(tester, 'closing_dialog');

      // The reconciliation rows are TextFields prefilled with 0.00; the first is cash.
      final cash = find.byWidgetPredicate((w) =>
          w is TextField &&
          (w.controller?.text == '0.00' ||
              (w.decoration?.hintText ?? '') == '0.00'));
      await env.waitFor(tester, cash, what: 'actual cash field');
      await tester.enterText(cash.first, '3.500');
      await env.pumpFor(tester, const Duration(milliseconds: 400));
      await env.tapText(tester, 'إظهار النتائج والمطابقة');
      await env.shot(tester, 'closing_reconciliation');
      await env.dumpTexts(tester, 'closing_reconciliation');
      if (find.text('إغلاق سريع').evaluate().isNotEmpty) {
        await env.tapText(tester, 'إغلاق سريع');
      }
      await env.shot(tester, 'closing_method_selected');
      await env.tapText(tester, 'تأكيد إغلاق الوردية', settle: const Duration(seconds: 3));
      await waitForPulses(tester, env, before + 1); // close is async (spinner)
      await env.pumpFor(tester, const Duration(seconds: 2)); // catch a (wrong) 2nd pulse
      await env.shot(tester, 'after_close');
      await env.dumpTexts(tester, 'after_close');

      final open = await env.db
          .customSelect("SELECT COUNT(*) c FROM shifts WHERE status = 'open'")
          .getSingle();
      expect(open.read<int>('c'), 0, reason: 'shift closed');
      expect(env.pulses.length - before, 1,
          reason: 'shift close pulses the drawer exactly once');
      expect(env.pulses.last.escPCount, 2);
    });
  }, timeout: const Timeout(Duration(seconds: 170)));
}




