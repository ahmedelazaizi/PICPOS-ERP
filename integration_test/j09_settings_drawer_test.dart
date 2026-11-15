// J9 — settings screens open (hardware/drawer, quick sale); the hardware
// «اختبار فتح الدرج» button pulses through the sink; the quick-sale drawer toggle
// «فتح الدرج عند قبض النقد» changes the pulse behaviour of a cash sale.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

import 'support/pos_flow.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J9 settings + drawer toggle', (tester) async {
    await runJourney(tester, 'J9', openShift: true, (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 2));
      await navigateViaSearch(tester, env, 'الإعدادات', tag: 'settings');
      await env.pumpFor(tester, const Duration(seconds: 2));
      await env.shot(tester, 'settings_screen');

      // Section list is the column right of the page (x 1075..1400).
      const sections = Rect.fromLTRB(1075, 200, 1400, 900);
      await tapTextIn(tester, env, 'الأجهزة والطباعة', sections);
      await env.shot(tester, 'section_hardware');
      await env.dumpTexts(tester, 'section_hardware');

      await tapTextIn(tester, env, 'البيع السريع', sections);
      await env.shot(tester, 'section_quick_sale');
      // Expand the policy row that holds the drawer toggle.
      await tapTextIn(tester, env, 'سياسة البيع السريع',
          const Rect.fromLTRB(0, 440, 1075, 500));
      await env.shot(tester, 'quick_sale_policy_expanded');
      await env.dumpTexts(tester, 'quick_sale_policy');
      env.log('loyalty text on settings page: '
          '${find.textContaining('ولاء').evaluate().isNotEmpty}');

      // The drawer row lives under the «الطباعة» step («الإيصال والدرج») of the
      // quick-sale settings (step list, right column; الدفع holds only the dialog).
      await tapTextIn(tester, env, 'الطباعة', const Rect.fromLTRB(1150, 360, 1400, 430));
      await env.shot(tester, 'quick_sale_payment_step');
      await env.dumpTexts(tester, 'quick_sale_payment_step');

      // Turn the drawer setting OFF.
      await env.waitFor(tester, find.text('فتح الدرج عند قبض النقد'),
          what: 'drawer setting row');
      final sw = switchInRowOf(tester, 'فتح الدرج عند قبض النقد');
      expect(sw, isNotNull, reason: 'drawer setting must have a switch');
      expect(tester.widget<Switch>(sw!).value, isTrue,
          reason: 'default: open drawer on cash = ON');
      await tester.tap(sw, warnIfMissed: false);
      await env.pumpFor(tester, const Duration(seconds: 1));
      await env.shot(tester, 'drawer_setting_off');
      expect(tester.widget<Switch>(switchInRowOf(tester, 'فتح الدرج عند قبض النقد')!).value,
          isFalse);

      // Save button label carries the pending-change count: «حفظ (1)».
      await env.tapFinder(tester, find.textContaining('حفظ ('),
          settle: const Duration(seconds: 2));
      expect(await env.db.getSettingValue('pos_open_drawer_on_print'), 'false',
          reason: 'setting persisted');

      // Cash sale on the POS: no pulse now.
      await tapTextAbove(tester, env, 'البيع السريع', 40);
      await env.pumpFor(tester, const Duration(seconds: 2));
      await scanCode(tester, env, '6290000000035');
      await pressPay(tester, env);
      await completePayment(tester, env, 'cash');
      await env.pumpFor(tester, const Duration(seconds: 2));
      await env.shot(tester, 'cash_sale_drawer_off');
      expect(env.pulses, isEmpty,
          reason: 'drawer setting OFF => cash sale must NOT pulse');
    });
  }, timeout: const Timeout(Duration(seconds: 170)));
}




