// J4 — credit sale as admin with a customer: no drawer pulse, customer balance up.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'support/pos_flow.dart';
import 'support/seed.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J4 credit sale with customer => no pulse', (tester) async {
    await runJourney(tester, 'J4', openShift: true, (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 3));
      await scanCode(tester, env, '6290000000028'); // tea 2.250
      await scanCode(tester, env, '6290000000028');
      await env.shot(tester, 'cart_credit_sale');
      await pressPay(tester, env);
      await completePayment(tester, env, 'credit',
          customerName: QaSeed.customerName);
      await env.pumpFor(tester, const Duration(seconds: 2));
      await env.shot(tester, 'after_credit_payment');
      await env.dumpTexts(tester, 'after_credit');

      final inv = await env.db
          .customSelect('SELECT COUNT(*) c, MAX(payment_method) m, MAX(total) t, MAX(customer_id) cid FROM sales_invoices')
          .getSingle();
      env.log('invoice: count=${inv.read<int>('c')} method=${inv.read<String?>('m')} total=${inv.read<double>('t')} cid=${inv.read<int?>('cid')}');
      expect(inv.read<int>('c'), 1);
      expect(inv.read<int?>('cid'), seed.customerId);
      final party = await env.db.getPartyById(seed.customerId);
      expect((party!.balance - 4.5).abs() < 0.0005, isTrue,
          reason: 'customer owes 4.500 after the credit sale (got ${party.balance})');
      expect(env.pulses, isEmpty, reason: 'credit sale must not open the drawer');
    });
  }, timeout: const Timeout(Duration(seconds: 150)));
}

