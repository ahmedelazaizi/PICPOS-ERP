// WIZ-7: أربعُ ملاحظاتٍ من التجربة الحيّة على 1920×1080 (داكن): تنبيهُ تجزئة
// كلمات المرور وتحذيرُ العملة مرةً واحدة، وحاشيةٌ لشريط التمرير، وصفحةُ النجاح
// بلا سطر تفعيلٍ مكرَّر وزرُّها مقروءٌ في الداكن.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_contrast.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_scroll_area.dart';

import 'first_run_server_kit.dart';
import 'first_run_test_kit.dart';

const _hashNote = 'تُخزَّن كلمات المرور مُجزَّأة (hash) ولا تُحفظ نصًّا.';
const _currencyBanner = 'العملة قرار نهائي';
const _currencyNoteBody =
    'تُختار مرة واحدة ولا تتغير بعد أول فاتورة. الدينار الأردني والجنيه المصري فقط.';
const _activationLine = 'فعّل النسخة من الإعدادات › حول.';

const _wide = Size(1920, 1080);

Finder _notes() => find.byKey(const Key('first_run_notes'));

Finder _inNotes(Finder f) => find.descendant(of: _notes(), matching: f);

/// يفتح المعالج على خطوة المستخدمين لمسار [path] من مسودّةٍ محفوظة.
Future<FirstRunHarness> _atUsersStep(
  WidgetTester tester,
  FirstRunPath path,
  Size size,
) async {
  final draft = FirstRunDraft(draftId: 'wiz7', path: path, step: 3, maxStep: 3);
  final settings = MemorySettings()
    ..values['setup_draft_v2'] = jsonEncode(draft.toJson());
  final h = FirstRunHarness(settings: settings);
  await h.pump(tester, size: size, dark: true);
  await tester.pumpAndSettle();
  return h;
}

/// اللونُ الفعليُّ لتعبئة الزرّ ونصِّه كما يُرسمان.
(Color fill, Color text) _buttonColors(WidgetTester tester, String key) {
  final button = find.byKey(Key(key));
  final material = tester.widget<Material>(
    find.descendant(of: button, matching: find.byType(Material)).first,
  );
  final label = find.descendant(of: button, matching: find.byType(RichText));
  final rich = tester.widgetList<RichText>(label).last;
  return (material.color!, rich.text.style!.color!);
}

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  group('تنبيه تجزئة كلمات المرور مرة واحدة وفي عمود الملاحظات', () {
    for (final path in [FirstRunPath.standalone, FirstRunPath.hq]) {
      // 1920: العمودُ بجانب النموذج؛ 1000 و700: يُطوى تحته.
      for (final size in const [_wide, Size(1000, 800), Size(700, 900)]) {
        testWidgets('${path.name} على ${size.width.toInt()}', (tester) async {
          useLocale(english: false);
          final h = await _atUsersStep(tester, path, size);
          expect(
            find.byKey(const Key('first_run_admin_password')),
            findsOneWidget,
          );
          expect(find.text(_hashNote), findsOneWidget);
          expect(_inNotes(find.text(_hashNote)), findsOneWidget);
          await h.teardown(tester);
        });
      }
    }
  });

  group('تحذير العملة مرة واحدة', () {
    for (final size in const [_wide, Size(700, 900)]) {
      testWidgets('الشريط في الجسم وحده على ${size.width.toInt()}', (
        tester,
      ) async {
        useLocale(english: false);
        final h = FirstRunHarness();
        await h.pump(tester, size: size, dark: true);
        await tapKey(tester, 'first_run_next'); // mode → company
        await tapKey(tester, 'first_run_pack_pos');
        await enterKey(tester, 'first_run_company_name', 'شركة الأمل');
        await tapKey(tester, 'first_run_next'); // → العملة والضريبة
        await tester.pumpAndSettle();
        expect(find.text(_currencyBanner), findsOneWidget);
        expect(_inNotes(find.text(_currencyBanner)), findsNothing);
        expect(find.text(_currencyNoteBody), findsNothing);
        expect(_inNotes(find.text('العملة')), findsNothing);
        await h.teardown(tester);
      });
    }
  });

  group('حاشية شريط التمرير', () {
    for (final english in [false, true]) {
      testWidgets(
        'البطاقات والحقول لا تقع تحت الشريط (${english ? 'LTR' : 'RTL'})',
        (tester) async {
          useLocale(english: english);
          final h = FirstRunHarness();
          await h.pump(tester, dark: true);
          await tapKey(tester, 'first_run_next'); // mode → company
          await tapKey(tester, 'first_run_next'); // خطأ: الباقة والاسم
          await tester.pumpAndSettle();
          final area = find.byType(FirstRunScrollArea);
          expect(
            find.descendant(of: area, matching: find.byType(Scrollbar)),
            findsWidgets,
            reason: 'شريط سطح المكتب',
          );
          final viewport = tester.getRect(area);
          for (final key in [
            'first_run_pack_pos',
            'first_run_company_name',
          ]) {
            final r = tester.getRect(find.byKey(Key(key)));
            // الشريط على الحافة اليسرى في RTL واليمنى في LTR؛ عرضُه حتى 10.
            final gutter = english
                ? viewport.right - r.right
                : r.left - viewport.left;
            expect(gutter, greaterThanOrEqualTo(12), reason: key);
          }
          await h.teardown(tester);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.windows),
      );
    }
  });

  group('صفحة النجاح', () {
    Future<FirstRunHarness> success(
      WidgetTester tester, {
      required bool dark,
      bool hq = false,
    }) async {
      final h = FirstRunHarness();
      await h.pump(tester, size: _wide, dark: dark);
      if (hq) {
        await fillHqUntilReview(tester);
      } else {
        await fillStandaloneUntilReview(tester);
      }
      await tapKey(tester, 'first_run_finish');
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('first_run_success_title')),
        findsOneWidget,
      );
      return h;
    }

    for (final hq in [false, true]) {
      testWidgets(
        'التفعيل مذكور مرة واحدة: البطاقة (${hq ? 'مقرّ' : 'مستقل'})',
        (tester) async {
          useLocale(english: false);
          final h = await success(tester, dark: true, hq: hq);
          expect(
            find.byKey(const Key('first_run_success_license_note')),
            findsOneWidget,
          );
          expect(find.text(_activationLine), findsNothing);
          expect(find.textContaining('فعّل النسخة'), findsNothing);
          await h.teardown(tester);
        },
      );
    }

    for (final (hq, key) in [
      (false, 'first_run_start'),
      (true, 'first_run_restart'),
    ]) {
      testWidgets('الداكن: نص $key بتباين ≥ 4.5:1', (tester) async {
        useLocale(english: false);
        final h = await success(tester, dark: true, hq: hq);
        final (fill, text) = _buttonColors(tester, key);
        final ratio = firstRunContrastRatio(text, fill);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: 'ratio=$ratio');
        await h.teardown(tester);
      });
    }

    testWidgets('الفاتح لا يتغيّر: أبيض على الأزرق الأساسي', (tester) async {
      useLocale(english: false);
      final h = await success(tester, dark: false);
      final (fill, text) = _buttonColors(tester, 'first_run_start');
      expect(fill, AppColors.primary);
      expect(text, Colors.white);
      await h.teardown(tester);
    });
  });
}
