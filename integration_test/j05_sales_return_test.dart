// J5 — return of a sold invoice through the quick-return flow:
// «مرتجع سريع» -> pick the invoice -> select all -> confirm -> refund.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'support/pos_flow.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J5 sales return of a sale', (tester) async {
    await runJourney(tester, 'J5', openShift: true, (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 3));
      // Setup sale (card, no pulse): 2 x coffee = 7.000
      await scanCode(tester, env, '6290000000011');
      await scanCode(tester, env, '6290000000011');
      await pressPay(tester, env);
      await completePayment(tester, env, 'card');
      await env.pumpFor(tester, const Duration(seconds: 2));
      final row = await env.db
          .customSelect('SELECT invoice_number n FROM sales_invoices LIMIT 1')
          .getSingle();
      final number = row.read<String>('n');
      env.log('sold invoice $number');
      final pulsesBefore = env.pulses.length;
      expect((await env.db.getProductById(seed.coffee))!.currentStock, 98);

      await env.tapText(tester, 'مرتجع سريع', settle: const Duration(seconds: 2));
      await env.waitFor(tester, find.text('اختر فاتورةً للمرتجع'),
          what: 'invoice picker');
      await env.shot(tester, 'return_invoice_picker');
      await env.tapText(tester, 'فاتورة \u200E#$number\u200E', settle: const Duration(seconds: 2));
      await env.waitFor(tester, find.text('تحديد الكلّ (مرتجعٌ كامل)'));
      await env.shot(tester, 'return_lines_editor');
      await env.tapText(tester, 'تحديد الكلّ (مرتجعٌ كامل)');
      await env.tapText(tester, 'تأكيد المرتجع', settle: const Duration(seconds: 2));
      await env.shot(tester, 'return_mode_cart');
      await env.dumpTexts(tester, 'return_mode');
      final refund = find.textContaining('استرداد 7');
      await env.waitFor(tester, refund, what: 'refund button');
      await tester.tap(refund.first, warnIfMissed: false);
      await env.pumpFor(tester, const Duration(seconds: 4));
      await env.shot(tester, 'after_return');
      await env.dumpTexts(tester, 'after_return');

      expect((await env.db.getProductById(seed.coffee))!.currentStock, 100,
          reason: 'stock restored after full return');
      final from = DateTime.now().subtract(const Duration(days: 1));
      final to = DateTime.now().add(const Duration(days: 1));
      final hist = await env.db.getSalesReturnHistoryEntries(from, to);
      expect(hist, isNotEmpty, reason: 'return listed in the history');
      env.log('pulses during return flow: ${env.pulses.length - pulsesBefore}');
      expect(find.textContaining('Exception'), findsNothing);
    });
  }, timeout: const Timeout(Duration(seconds: 150)));
}


