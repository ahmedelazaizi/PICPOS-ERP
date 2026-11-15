// J8 — reports open without exceptions: after one cash sale the reports hub shows
// today's sales; the sales report and the inventory reports open.
import 'package:flutter_test/flutter_test.dart';

import 'support/pos_flow.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J8 reports open (sales, inventory)', (tester) async {
    await runJourney(tester, 'J8', openShift: true, (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 3));
      await scanCode(tester, env, '6290000000011'); // 3.500
      await pressPay(tester, env);
      await completePayment(tester, env, 'cash');
      await env.pumpFor(tester, const Duration(seconds: 2));

      await navigateViaSearch(tester, env, 'التقارير', tag: 'reports');
      await env.pumpFor(tester, const Duration(seconds: 3));
      await env.shot(tester, 'reports_hub_after_sale');
      await env.dumpTexts(tester, 'reports_hub');
      expect(find.text('تقارير المبيعات'), findsWidgets);
      // Soft check: asserted at the end so the other report screens still run.
      final hubShowsExact = find.textContaining('3.500').evaluate().isNotEmpty;
      env.log('reports hub shows 3.500 exactly: $hubShowsExact');

      // Sales report.
      await env.tapText(tester, 'تقرير المبيعات', settle: const Duration(seconds: 4));
      await env.shot(tester, 'sales_report');
      await env.dumpTexts(tester, 'sales_report');
      expect(find.textContaining('Exception'), findsNothing);

      // Inventory reports (hub list item on the side).
      await navigateViaSearch(tester, env, 'التقارير', tag: 'reports2');
      await env.pumpFor(tester, const Duration(seconds: 2));
      await env.tapText(tester, 'تقارير المخزون', settle: const Duration(seconds: 3));
      await env.shot(tester, 'inventory_reports');
      await env.dumpTexts(tester, 'inventory_reports');
      expect(hubShowsExact, isTrue,
          reason: "DEFECT-051 (registered): reports hub KPI shows today's net sales of 3.500 JOD "
              'rounded to a whole number (see reports_hub_after_sale.png)');
    });
  }, timeout: const Timeout(Duration(seconds: 170)));
}


