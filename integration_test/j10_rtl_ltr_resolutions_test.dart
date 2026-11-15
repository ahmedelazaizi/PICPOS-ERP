// J10 — Arabic RTL and English LTR on the POS at 1366x768 and 1920x1080:
// screenshots + overflow assertions (collected for the whole run).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/pos_flow.dart';
import 'support/visual_harness.dart';

void main() {
  visualBinding;
  testWidgets('J10 RTL/LTR x 2 resolutions', (tester) async {
    await runJourney(tester, 'J10', openShift: true, (env, seed) async {
      for (final size in const [Size(1366, 768), Size(1920, 1080)]) {
        env.setWindow(tester, size.width, size.height);
        await env.pumpFor(tester, const Duration(seconds: 2));
        final tag = '${size.width.toInt()}x${size.height.toInt()}';

        // Arabic (RTL), with a two-line cart.
        await env.tapText(tester, 'العربية', settle: const Duration(seconds: 2));
        await scanCode(tester, env, '6290000000011');
        await scanCode(tester, env, '6290000000035');
        await env.shot(tester, 'ar_rtl_$tag');
        await env.dumpTexts(tester, 'ar_$tag');
        final dirAr = Directionality.of(tester.element(find.byType(Scaffold).first));
        expect(dirAr, TextDirection.rtl, reason: 'Arabic UI must be RTL');

        // English (LTR).
        await env.tapText(tester, 'English', settle: const Duration(seconds: 2));
        await env.shot(tester, 'en_ltr_$tag');
        await env.dumpTexts(tester, 'en_$tag');
        final dirEn = Directionality.of(tester.element(find.byType(Scaffold).first));
        expect(dirEn, TextDirection.ltr, reason: 'English UI must be LTR');
        await env.tapText(tester, 'Arabic', settle: const Duration(seconds: 1))
            .catchError((_) {});
      }
      env.resetWindow(tester);
    });
  }, timeout: const Timeout(Duration(seconds: 170)));
}

