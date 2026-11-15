// J2 — cash sale of two products -> payment dialog -> cash tendering -> save ->
// receipt preview ("الفاتورة السابقة") renders -> the drawer pulse reaches the
// real CashDrawerServiceIO.rawSink exactly once (one ESC/POS write = pins 0 and 1).
import 'package:flutter_test/flutter_test.dart';

import 'support/pos_flow.dart';
import 'support/seed.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J2 cash sale + receipt preview + one drawer pulse',
      (tester) async {
    await runJourney(tester, 'J2', (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 3));
      await env.shot(tester, 'pos_empty');

      await scanCode(tester, env, '6290000000011'); // coffee 3.500
      await scanCode(tester, env, '6290000000028'); // tea 2.250
      await env.shot(tester, 'cart_two_items');
      await env.dumpTexts(tester, 'cart');
      expect(find.textContaining(QaSeed.coffeeName), findsWidgets,
          reason: 'coffee line must be in the cart');
      expect(find.textContaining(QaSeed.teaName), findsWidgets);
      expect(find.textContaining('5.750'), findsWidgets,
          reason: 'total 3.500 + 2.250 = 5.750 (3 decimals, JOD)');

      expect(env.pulses, isEmpty, reason: 'no pulse before paying');
      await pressPay(tester, env);
      await completePayment(tester, env, 'cash');
      await env.pumpFor(tester, const Duration(seconds: 2));
      await env.shot(tester, 'after_cash_payment');
      await env.dumpTexts(tester, 'after_payment');

      // The invoice is in the DB.
      final inv = await env.db
          .customSelect('SELECT COUNT(*) c, MAX(total) t FROM sales_invoices')
          .getSingle();
      expect(inv.read<int>('c'), 1, reason: 'exactly one invoice saved');
      expect((inv.read<double>('t') - 5.75).abs() < 0.0005, isTrue);

      // Receipt preview: the in-app "previous invoice" dialog.
      await env.tapText(tester, 'الفاتورة السابقة',
          settle: const Duration(seconds: 2));
      await env.shot(tester, 'receipt_preview');
      expect(find.textContaining('فاتورة \u200E#'), findsWidgets,
          reason: 'receipt preview shows the invoice number');
      expect(find.textContaining(QaSeed.coffeeName), findsWidgets);
      expect(find.text('إعادة الطباعة'), findsOneWidget);

      // Drawer: exactly one raw write containing both pin commands.
      expect(env.pulses.length, 1, reason: 'cash sale => exactly one pulse');
      expect(env.pulses.single.escPCount, 2, reason: 'ESC p 0 + ESC p 1');
    });
  }, timeout: const Timeout(Duration(seconds: 150)));
}
