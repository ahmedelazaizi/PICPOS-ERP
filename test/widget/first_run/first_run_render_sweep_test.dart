// كل خطوة × العربية/الإنجليزية × الفاتح/الداكن على 1366×768 (وعرض ضيّق 700):
// بلا فيض ولا استثناء، والاتجاه من اللغة، وفي الإنجليزية بلا مفتاح ناقص،
// وفي الداكن تباينُ النص الأساسي والخافت ≥ 3.0 على خلفيّته.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/picpos_shell/picpos_surface.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_view_state.dart';

import 'first_run_test_kit.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

MemorySettings _seeded(int step) {
  final d = const FirstRunDraft(draftId: 'sweep').copyWith(
    step: step,
    maxStep: 5,
    pack: FirstRunPack.restaurant,
    companyName: 'مطعم الياسمين',
    currency: 'JOD',
    vatRate: 16,
    branchName: 'الفرع الرئيسي',
    warehouseName: 'المخزن الرئيسي',
  );
  return MemorySettings()..values['setup_draft_v2'] = jsonEncode(d.toJson());
}

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  for (final english in [false, true]) {
    for (final dark in [false, true]) {
      final tag = '${english ? 'EN/LTR' : 'AR/RTL'} · ${dark ? 'dark' : 'light'}';
      group(tag, () {
        for (var step = 0; step < 6; step++) {
          testWidgets('الخطوة ${step + 1} بلا فيض', (tester) async {
            useLocale(english: english);
            final h = FirstRunHarness(settings: _seeded(step));
            await h.pump(tester, dark: dark);
            expect(tester.takeException(), isNull);
            expect(find.byKey(const Key('first_run_step_title')), findsOneWidget);

            final dir = tester.widget<Directionality>(find
                .ancestor(
                  of: find.byType(Scaffold),
                  matching: find.byType(Directionality),
                )
                .first);
            expect(dir.textDirection,
                english ? TextDirection.ltr : TextDirection.rtl);
            if (english) {
              expect(I18nCatalog.missingKeys, isEmpty,
                  reason: '${I18nCatalog.missingKeys}');
            }
            if (dark) {
              final ctx = tester.element(find.byKey(const Key('first_run_step_title')));
              final bg = Theme.of(ctx).scaffoldBackgroundColor;
              final title = tester
                  .widget<Text>(find.byKey(const Key('first_run_step_title')))
                  .style!
                  .color!;
              expect(_contrast(title, bg), greaterThanOrEqualTo(3.0));
              expect(_contrast(ctx.picposMuted, ctx.picposCard),
                  greaterThanOrEqualTo(3.0));
              expect(_contrast(ctx.picposBrandInk, ctx.picposCard),
                  greaterThanOrEqualTo(3.0));
            }
            await h.teardown(tester);
          });
        }
      });
    }
  }

  // الصفحاتُ الفرعيّة: «العملة والضريبة» (مستقلّ/مقرّ) و«مستخدمو الفروع
  // والأوفلاين» (مقرّ) بلا فيض ولا مفتاحِ ترجمةٍ ناقص، فاتحاً وداكناً وبعرضٍ ضيّق.
  for (final english in [false, true]) {
    for (final dark in [false, true]) {
      for (final w in [1366.0, 700.0]) {
        final tag =
            '${english ? 'EN' : 'AR'} · ${dark ? 'dark' : 'light'} · $w';
        for (final (path, step, page) in [
          (FirstRunPath.standalone, 1, 1),
          (FirstRunPath.hq, 1, 0),
          (FirstRunPath.hq, 1, 1),
          (FirstRunPath.hq, 3, 0),
          (FirstRunPath.hq, 3, 1),
        ]) {
          testWidgets('صفحة فرعية ${path.name}/خطوة $step/صفحة $page · $tag',
              (tester) async {
            useLocale(english: english);
            final d = const FirstRunDraft(draftId: 'sweep').copyWith(
              path: path,
              step: step,
              maxStep: 5,
              pack: FirstRunPack.restaurant,
              companyName: 'مطعم الياسمين',
              currency: 'JOD',
              branchName: 'الفرع الرئيسي',
              warehouseName: 'المخزن الرئيسي',
              branches: path == FirstRunPath.hq
                  ? const [FirstRunBranchRow(code: 'AMM', name: 'عمّان')]
                  : const [],
              hqUsers: step == 3
                  ? const [FirstRunUserRow(name: 'س', username: 'u1', rowId: 1)]
                  : const [],
            );
            final settings = MemorySettings()
              ..values['setup_draft_v2'] = jsonEncode(d.toJson());
            final h = FirstRunHarness(settings: settings);
            await h.pump(tester, dark: dark, size: Size(w, 900));
            h.container.read(firstRunSubPageProvider.notifier).select(page);
            await tester.pump();
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(find.byKey(const Key('first_run_step_title')), findsOneWidget);
            if (english) {
              expect(I18nCatalog.missingKeys, isEmpty,
                  reason: '${I18nCatalog.missingKeys}');
            }
            await h.teardown(tester);
          });
        }
      }
    }
  }
  testWidgets('عرض ضيّق 700 يستعمل ستيبراً مضغوطاً بلا فيض', (tester) async {
    useLocale(english: true);
    final h = FirstRunHarness(settings: _seeded(1));
    await h.pump(tester, size: const Size(700, 900));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Step 2 of 6'), findsOneWidget);
    await h.teardown(tester);
  });

  testWidgets('125% و150% DPI على 1366×768 بلا فيض في خطوتي الشركة والمراجعة',
      (tester) async {
    for (final scale in [1.25, 1.5]) {
      for (final step in [1, 5]) {
        useLocale(english: false);
        final h = FirstRunHarness(settings: _seeded(step));
        await h.pump(tester, size: Size(1366 / scale, 768 / scale));
        expect(tester.takeException(), isNull, reason: 'scale $scale step $step');
        await h.teardown(tester);
      }
    }
  });
}
