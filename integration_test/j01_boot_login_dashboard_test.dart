// J1 — boot the real app on a temp DB, first-run setup, admin login, dashboard
// renders with no exceptions and no RenderFlex overflow.
import 'package:flutter_test/flutter_test.dart';

import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J1 boot + login + dashboard', (tester) async {
    await runJourney(tester, 'J1', (env, seed) async {
      await env.pumpFor(tester, const Duration(seconds: 4));
      await env.shot(tester, 'after_login_home');
      await env.dumpTexts(tester, 'home');
      expect(env.visibleTexts(tester), isNotEmpty);
      await env.probeBindingScreenshot(tester);
    });
  }, timeout: const Timeout(Duration(seconds: 120)));
}


