// J3 — card sale: payment dialog -> card -> saved; the drawer must NOT pulse.
import 'package:flutter_test/flutter_test.dart';

import 'support/pos_flow.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J3 card sale => no drawer pulse', (tester) async {
    await runJourney(tester, 'J3', openShift: true, (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 3));
      await scanCode(tester, env, '6290000000011');
      await scanCode(tester, env, '6290000000035'); // water 0.500
      await env.shot(tester, 'cart_card_sale');
      await pressPay(tester, env);
      await completePayment(tester, env, 'card');
      await env.pumpFor(tester, const Duration(seconds: 2));
      await env.shot(tester, 'after_card_payment');
      await env.dumpTexts(tester, 'after_card');

      final inv = await env.db
          .customSelect('SELECT COUNT(*) c, MAX(payment_method) m, MAX(total) t FROM sales_invoices')
          .getSingle();
      env.log('invoice: count=${inv.read<int>('c')} method=${inv.read<String?>('m')} total=${inv.read<double>('t')}');
      expect(inv.read<int>('c'), 1, reason: 'card sale saved');
      expect((inv.read<double>('t') - 4.0).abs() < 0.0005, isTrue);
      expect(env.pulses, isEmpty, reason: 'card sale must not open the drawer');

      await env.tapText(tester, 'الفاتورة السابقة', settle: const Duration(seconds: 2));
      await env.shot(tester, 'receipt_preview_card');
      expect(find.textContaining('فاتورة \u200E#'), findsWidgets);
      expect(env.pulses, isEmpty);
    });
  }, timeout: const Timeout(Duration(seconds: 150)));
}

