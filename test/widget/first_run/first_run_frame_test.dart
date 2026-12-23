// إطار المعالج (WIZ-2 / T2): شريطٌ جانبيّ بالخطوات و«قراراتك حتى الآن»، «التالي»
// مفعَّلٌ دائماً ويُبقي الخطوةَ ويُظهر الخطأَ عند الحقل المسؤول مع النصّ العامّ
// في `first_run_error`، وعمودُ الملاحظات بجانب النموذج ≥ 1440 ويُطوى دونه،
// وسطرُ التفعيل في صفحة النجاح فقط.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_steps.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_stepper.dart';

import 'first_run_test_kit.dart';

FilledButton _next(WidgetTester t) =>
    t.widget<FilledButton>(find.byKey(const Key('first_run_next')));

int _railSteps() {
  var n = 0;
  while (find.byKey(Key('first_run_step_$n')).evaluate().isNotEmpty) {
    n++;
  }
  return n;
}

Finder _inField(String key, Finder what) =>
    find.descendant(of: find.byKey(Key(key)), matching: what);

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  group('الشريط الجانبي', () {
    for (final path in [
      FirstRunPath.standalone,
      FirstRunPath.hq,
      FirstRunPath.branch,
    ]) {
      testWidgets('يعرض خطوات مسار ${path.name} كلَّها وبطاقة «قراراتك»',
          (tester) async {
        useLocale(english: false);
        final h = FirstRunHarness();
        await h.pump(tester);
        expect(find.byKey(const Key('first_run_license_note')), findsNothing);
        expect(find.text('يمكن التفعيل لاحقًا من الإعدادات › حول'), findsNothing);
        expect(
          find.descendant(
            of: find.byKey(const Key('first_run_notes')),
            matching: find.textContaining('التفعيل'),
          ),
          findsNothing,
        );
        await tapKey(tester, 'first_run_path_${path.name}');
        expect(_railSteps(), stepsFor(path).length);
        // المستقلّ والمقرّ والفرع: ستُّ خطواتٍ في الكود الحالي.
        expect(_railSteps(), 6);
        expect(find.byKey(const Key('first_run_decisions')), findsOneWidget);
        expect(find.text('قراراتك حتى الآن'), findsOneWidget);
        expect(find.byKey(const Key('first_run_autosave_note')), findsOneWidget);
        expect(find.textContaining('بدون كلمات المرور'), findsWidgets);
        // الشركةُ (مستقل/مقرّ) صفحتان في الشريط؛ والفرعُ بلا صفحاتٍ فرعيّةٍ للشركة.
        expect(find.byKey(const Key('first_run_step_1_sub_0')),
            path == FirstRunPath.branch ? findsNothing : findsOneWidget);
        expect(find.byKey(const Key('first_run_step_1_sub_1')),
            path == FirstRunPath.branch ? findsNothing : findsOneWidget);
        expect(find.byKey(const Key('first_run_step_3_sub_1')),
            path == FirstRunPath.hq ? findsOneWidget : findsNothing);
        await h.teardown(tester);
      });
    }

    testWidgets('«قراراتك» تعكس العملة المختارة وتعرض «لم تختر بعد» قبلها',
        (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      final card = find.byKey(const Key('first_run_decisions'));
      expect(find.descendant(of: card, matching: find.text('لم تختر بعد')),
          findsOneWidget);
      await tapKey(tester, 'first_run_next');
      await enterKey(tester, 'first_run_company_name', 'شركة');
      await tapKey(tester, 'first_run_next'); // العملة والضريبة
      await tapKey(tester, 'first_run_currency_EGP');
      expect(find.descendant(of: card, matching: find.text('EGP')),
          findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('لم تختر بعد')),
          findsNothing);
      expect(find.descendant(of: card, matching: find.text('admin')),
          findsOneWidget);
      await h.teardown(tester);
    });

    testWidgets('الستيبر يقبل صفحاتٍ فرعيّةً لكلّ خطوة (الافتراضيّ 1 بلا قائمة)',
        (tester) async {
      useLocale(english: false);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: FirstRunStepper(
            titles: const ['أ', 'ب', 'ج'],
            current: 1,
            maxStep: 1,
            onSelect: (_) {},
            subPages: const [
              [],
              ['ب-١', 'ب-٢'],
              ['ج'],
            ],
            subIndex: 1,
          ),
        ),
      ));
      expect(find.byKey(const Key('first_run_step_1_sub_0')), findsOneWidget);
      expect(find.byKey(const Key('first_run_step_1_sub_1')), findsOneWidget);
      // صفحةٌ واحدةٌ أو فارغةٌ ⇒ لا عناصرَ فرعيّة.
      expect(find.byKey(const Key('first_run_step_0_sub_0')), findsNothing);
      expect(find.byKey(const Key('first_run_step_2_sub_0')), findsNothing);
    });
  });

  group('«التالي» مفعَّلٌ دائماً', () {
    testWidgets('خطوةٌ غير صالحة: يبقى الخطوةَ ويُظهر الخطأ عند الحقل والتذييل',
        (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      await tapKey(tester, 'first_run_next'); // mode → company
      expect(h.container.read(firstRunControllerProvider).draft.step, 1);

      expect(_next(tester).onPressed, isNotNull);
      expect(find.byKey(const Key('first_run_error')), findsNothing);
      await tapKey(tester, 'first_run_next'); // اسم الشركة فارغ
      await tester.pump();
      await tester.pump();

      expect(h.container.read(firstRunControllerProvider).draft.step, 1,
          reason: 'لا تقدّم');
      // النصّ العامّ في التذييل + النصّ نفسه عند الحقل المسؤول.
      expect(
        find.descendant(
          of: find.byKey(const Key('first_run_error')),
          matching: find.text('أدخل اسم الشركة.'),
        ),
        findsOneWidget,
      );
      expect(_inField('first_run_company_name', find.text('أدخل اسم الشركة.')),
          findsOneWidget);
      // التلميح بجانب «التالي» يكرّر البانر حرفياً فيختفي ما دام البانر معروضاً.
      expect(find.byKey(const Key('first_run_blocked_hint')), findsNothing);
      // الحقلُ المسؤول مُركَّز.
      final editable = tester.widget<EditableText>(
          _inField('first_run_company_name', find.byType(EditableText)));
      expect(editable.focusNode.hasFocus, isTrue);
      // حقلٌ آخر بلا خطأ.
      expect(_inField('first_run_branch_name', find.text('أدخل اسم الشركة.')),
          findsNothing);

      // الكتابةُ تمسح الخطأ من الحقل ومن التذييل.
      await enterKey(tester, 'first_run_company_name', 'شركة');
      expect(find.byKey(const Key('first_run_error')), findsNothing);
      expect(_inField('first_run_company_name', find.text('أدخل اسم الشركة.')),
          findsNothing);
      await h.teardown(tester);
    });

    testWidgets('كلمة مرور قصيرة: الخطأ عند حقل كلمة المرور لا حقلٍ آخر',
        (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      await tapKey(tester, 'first_run_next');
      await enterKey(tester, 'first_run_company_name', 'شركة');
      await tapKey(tester, 'first_run_next'); // العملة والضريبة
      await tapKey(tester, 'first_run_currency_JOD');
      await tapKey(tester, 'first_run_next'); // storage
      await tapKey(tester, 'first_run_next'); // users
      await enterKey(tester, 'first_run_admin_password', 'short');
      await tapKey(tester, 'first_run_next');
      await tester.pump();
      await tester.pump();
      const msg = 'كلمة مرور المسؤول يجب أن تكون 8 أحرف على الأقل.';
      expect(h.container.read(firstRunControllerProvider).draft.step, 3);
      expect(_inField('first_run_admin_password', find.text(msg)),
          findsOneWidget);
      expect(_inField('first_run_admin_password_confirm', find.text(msg)),
          findsNothing);
      expect(
        tester
            .widget<EditableText>(
                _inField('first_run_admin_password', find.byType(EditableText)))
            .focusNode
            .hasFocus,
        isTrue,
      );
      await h.teardown(tester);
    });

    testWidgets('«إنهاء» على مراجعةٍ غير صالحة يقفز لأوّل خطوةٍ فاشلةٍ ويُظهر الخطأ',
        (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      await fillStandaloneUntilReview(tester);
      // تُمسح كلماتُ المرور كما عند الاستئناف.
      h.container
          .read(firstRunControllerProvider.notifier)
          .updateSecrets((_) => const FirstRunSecrets());
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('first_run_finish')))
            .onPressed,
        isNotNull,
      );
      await tapKey(tester, 'first_run_finish');
      await tester.pump();
      await tester.pump();
      expect(h.container.read(firstRunControllerProvider).draft.currentStep,
          FirstRunStep.users);
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      expect(
          _inField('first_run_admin_password', find.textContaining('8 أحرف')),
          findsOneWidget);
      await h.teardown(tester);
    });
  });

  group('عمود الملاحظات', () {
    Future<FirstRunHarness> pumpAt(WidgetTester tester, double w) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester, size: Size(w, 900));
      expect(find.byKey(const Key('first_run_notes')), findsOneWidget);
      return h;
    }

    testWidgets('≥ 1440: بجانب النموذج لا تحته', (tester) async {
      final h = await pumpAt(tester, 1440);
      final notes = tester.getRect(find.byKey(const Key('first_run_notes')));
      final title = tester.getRect(find.byKey(const Key('first_run_step_title')));
      // في RTL: العمودُ على يسار النموذج وبمحاذاة رأسه.
      expect(notes.right, lessThanOrEqualTo(title.left + 1));
      expect((notes.top - title.top).abs(), lessThan(30));
      await h.teardown(tester);
    });

    testWidgets('< 1440: يُطوى تحت النموذج', (tester) async {
      final h = await pumpAt(tester, 1366);
      final notes = tester.getRect(find.byKey(const Key('first_run_notes')));
      final title = tester.getRect(find.byKey(const Key('first_run_step_title')));
      expect(notes.top, greaterThan(title.bottom + 100));
      await h.teardown(tester);
    });

    testWidgets('الإنجليزيّة: لا مفتاحَ ترجمةٍ ناقص في الإطار', (tester) async {
      useLocale(english: true);
      final h = FirstRunHarness();
      await h.pump(tester, size: const Size(1440, 900));
      expect(find.text('Your decisions so far'), findsOneWidget);
      expect(find.text('Notes for this step'), findsOneWidget);
      await tapKey(tester, 'first_run_next');
      await tapKey(tester, 'first_run_next');
      await tester.pump();
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      expect(I18nCatalog.missingKeys, isEmpty);
      await h.teardown(tester);
    });
  });

  testWidgets('صفحة النجاح تحمل سطر «يمكن التفعيل لاحقًا»', (tester) async {
    useLocale(english: false);
    final h = FirstRunHarness();
    await h.pump(tester);
    await fillStandaloneUntilReview(tester);
    await tapKey(tester, 'first_run_finish');
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('first_run_success_title')), findsOneWidget);
    final note = find.byKey(const Key('first_run_success_license_note'));
    expect(note, findsOneWidget);
    expect(find.descendant(
            of: note, matching: find.text('يمكن التفعيل لاحقًا من الإعدادات › حول')),
        findsOneWidget);
    await h.teardown(tester);
  });
}
