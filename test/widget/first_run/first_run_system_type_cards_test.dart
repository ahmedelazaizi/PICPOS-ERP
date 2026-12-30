// أولُ تشغيل يعرض أنواعَ النظام الأربعة بأسمائها؛ «لايت» بلا ذكرٍ للمحاسبة ولا
// «النظام الكامل»، و«الكاملة» لا تنقص خياراً. والكافيه يُنهى كافيهاً.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';

import 'first_run_test_kit.dart';

const _names = ['تجزئة / سوبرماركت', 'مطعم', 'كافيه', 'شامل'];

Finder _inPack(String pack, Finder matching) => find.descendant(
  of: find.byKey(Key('first_run_pack_$pack')),
  matching: matching,
);

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() {
    EffectiveEdition.debugOverride = null;
    useLocale(english: false);
  });

  Future<FirstRunHarness> companyStep(WidgetTester tester) async {
    useLocale(english: false);
    final h = FirstRunHarness();
    await h.pump(tester);
    await tapKey(tester, 'first_run_next');
    return h;
  }

  testWidgets('lite shows exactly the four types, no accounting wording', (
    tester,
  ) async {
    EffectiveEdition.debugOverride = 'lite';
    final h = await companyStep(tester);

    final packs = ['pos', 'restaurant', 'cafe', 'full'];
    for (var i = 0; i < packs.length; i++) {
      expect(
        _inPack(packs[i], find.text(_names[i])),
        findsOneWidget,
        reason: packs[i],
      );
    }
    expect(find.byKey(const Key('first_run_pack_business')), findsNothing);
    expect(find.textContaining('محاسب'), findsNothing);
    expect(find.textContaining('النظام الكامل'), findsNothing);
    await h.teardown(tester);
  });

  testWidgets('full keeps every earlier choice and adds the cafe', (
    tester,
  ) async {
    EffectiveEdition.debugOverride = 'full';
    final h = await companyStep(tester);

    expect(_inPack('pos', find.text('نقطة بيع فقط')), findsOneWidget);
    expect(_inPack('business', find.text(_names[0])), findsOneWidget);
    expect(_inPack('business', find.textContaining('محاسبة')), findsOneWidget);
    expect(_inPack('restaurant', find.text(_names[1])), findsOneWidget);
    expect(_inPack('cafe', find.text(_names[2])), findsOneWidget);
    expect(_inPack('full', find.text(_names[3])), findsOneWidget);
    await h.teardown(tester);
  });

  testWidgets('cafe finishes as a cafe with tables, kitchen and delivery', (
    tester,
  ) async {
    EffectiveEdition.debugOverride = 'lite';
    useLocale(english: false);
    final h = FirstRunHarness();
    await h.pump(tester);
    await fillStandaloneUntilReview(tester, pack: 'cafe');
    await tapKey(tester, 'first_run_finish');
    await tester.pump(const Duration(milliseconds: 50));

    final s = h.persistence.settings;
    expect(s['business_profile'], 'cafe');
    expect(s['industry_mode'], 'cafe');
    expect(s['feature.pos.tables'], 'true');
    expect(s['feature.pos.delivery'], 'true');
    await h.teardown(tester);
  });
}
