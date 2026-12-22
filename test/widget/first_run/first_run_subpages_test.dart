// الصفحاتُ الفرعيّة (WIZ-3 / T3+T4): الشركةُ صفحتان «المنشأة والباقة/الفروع» ثم
// «العملة والضريبة»؛ المستخدمون في المقرّ «المسؤول وكلمة المطوّر» ثم «مستخدمو
// الفروع والأوفلاين». «التالي» داخل الخطوة يتنقّل بين صفحاتها دون تغيير
// `draft.step`، وفشلُ التحقّق الكاملِ بسبب صفحةٍ سابقةٍ يقفز إليها، والفهرسُ
// الفرعيُّ عرضٌ فقط (يعود 0 مع تبدّل الخطوة).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_controller.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_view_state.dart';

import 'first_run_test_kit.dart';

const _nameEmpty = 'أدخل اسم الشركة.';

FirstRunDraft _standalone({
  int step = 1,
  int maxStep = 1,
  String name = '',
  String currency = '',
}) =>
    const FirstRunDraft(draftId: 'sub-1').copyWith(
      step: step,
      maxStep: maxStep,
      companyName: name,
      currency: currency,
      branchName: 'الفرع',
      warehouseName: 'المخزن',
      checks: const FirstRunChecks(storageChecked: true),
    );

FirstRunDraft _hq({
  int step = 3,
  int maxStep = 3,
  List<FirstRunUserRow> users = const [],
}) =>
    const FirstRunDraft(draftId: 'sub-2', path: FirstRunPath.hq).copyWith(
      step: step,
      maxStep: maxStep,
      companyName: 'شركة',
      currency: 'JOD',
      branchName: 'الرئيسي',
      warehouseName: 'المخزن',
      branches: const [FirstRunBranchRow(code: 'AMM', name: 'عمّان')],
      hqUsers: users,
      checks: const FirstRunChecks(provisioned: true),
    );

Future<FirstRunHarness> _open(WidgetTester tester, FirstRunDraft d) async {
  useLocale(english: false);
  final settings = MemorySettings();
  settings.values['setup_draft_v2'] = jsonEncode(d.toJson());
  final h = FirstRunHarness(settings: settings);
  await h.pump(tester, size: const Size(1366, 900));
  return h;
}

FirstRunUiState _state(FirstRunHarness h) =>
    h.container.read(firstRunControllerProvider);
int _sub(FirstRunHarness h) => h.container.read(firstRunSubPageProvider);
Finder _inField(String key, Finder what) =>
    find.descendant(of: find.byKey(Key(key)), matching: what);

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  group('الشركة صفحتان', () {
    testWidgets('الشريط يعرض العنوانين تحت الخطوة، والصفحة الأولى بلا العملة',
        (tester) async {
      final h = await _open(tester, _standalone());
      expect(find.byKey(const Key('first_run_step_1_sub_0')), findsOneWidget);
      expect(find.byKey(const Key('first_run_step_1_sub_1')), findsOneWidget);
      expect(_inField('first_run_step_1_sub_0', find.text('المنشأة والباقة')),
          findsOneWidget);
      expect(_inField('first_run_step_1_sub_1', find.text('العملة والضريبة')),
          findsOneWidget);
      expect(find.text('المنشأة والباقة'), findsOneWidget);
      expect(find.text('العملة والضريبة'), findsOneWidget);
      expect(find.byKey(const Key('first_run_company_name')), findsOneWidget);
      expect(find.byKey(const Key('first_run_currency_JOD')), findsNothing);
      // الخطواتُ الأخرى بلا قائمةٍ فرعيّة.
      expect(find.byKey(const Key('first_run_step_2_sub_0')), findsNothing);
      await h.teardown(tester);
    });

    testWidgets('«التالي» غير صالحة: يبقى ويُظهر الخطأ بجانب الحقل', (tester) async {
      final h = await _open(tester, _standalone());
      await tapKey(tester, 'first_run_next');
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 1);
      expect(_sub(h), 0);
      expect(find.byKey(const Key('first_run_company_name')), findsOneWidget);
      expect(_inField('first_run_company_name', find.text(_nameEmpty)),
          findsOneWidget);
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      // الكتابةُ تمسح الخطأ.
      await enterKey(tester, 'first_run_company_name', 'شركة');
      expect(find.byKey(const Key('first_run_error')), findsNothing);
      await h.teardown(tester);
    });

    testWidgets('«التالي» صالحة تنقل لـ«العملة والضريبة» دون تغيير draft.step ثم «السابق» يرجع',
        (tester) async {
      // عملةٌ صالحةٌ: لولا الصفحةُ الفرعيّةُ لتقدّمت الخطوةُ كلُّها.
      final h = await _open(tester, _standalone(name: 'شركة', currency: 'JOD'));
      await tapKey(tester, 'first_run_next');
      expect(_state(h).draft.step, 1, reason: 'الخطوةُ لم تتغيّر');
      expect(_sub(h), 1);
      expect(find.byKey(const Key('first_run_currency_JOD')), findsOneWidget);
      expect(find.byKey(const Key('first_run_company_name')), findsNothing);

      await tapKey(tester, 'first_run_back');
      expect(_state(h).draft.step, 1);
      expect(_sub(h), 0);
      expect(find.byKey(const Key('first_run_company_name')), findsOneWidget);
      await h.teardown(tester);
    });

    testWidgets('الصفحة الأخيرة: العملة غير مختارة تُظهر الخطأ عند البطاقتين',
        (tester) async {
      final h = await _open(tester, _standalone(name: 'شركة'));
      await tapKey(tester, 'first_run_next'); // → page 1
      await tapKey(tester, 'first_run_next'); // الصفحة الأخيرة: تحقّق كامل
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 1);
      expect(_sub(h), 1);
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      // السطرُ الملتصق بالبطاقتين غير سطر التذييل.
      final msg = find.textContaining('اختر العملة');
      expect(msg, findsAtLeastNWidgets(2));
      await tapKey(tester, 'first_run_currency_JOD');
      expect(find.byKey(const Key('first_run_error')), findsNothing);
      await tapKey(tester, 'first_run_next');
      expect(_state(h).draft.step, 2, reason: 'الصفحة الأخيرة تنقل للخطوة التالية');
      expect(_sub(h), 0, reason: 'الفهرسُ الفرعيّ يعود 0 مع الخطوة');
      await h.teardown(tester);
    });

    testWidgets('اقتراح رمز الفرع على الشاشة فقط ولا يغيّر branchCode', (tester) async {
      final h = await _open(
          tester, _standalone(name: 'شركة').copyWith(branchName: 'Main Branch'));
      expect(find.byKey(const Key('first_run_branch_code_suggestion')),
          findsOneWidget);
      expect(find.text('رمز مقترح: MAI'), findsOneWidget);
      expect(_state(h).draft.branchCode, isEmpty);
      // رمزٌ مكتوبٌ بيد المستخدم ⇒ لا اقتراح.
      await enterKey(tester, 'first_run_branch_code', 'ZZ');
      expect(find.byKey(const Key('first_run_branch_code_suggestion')),
          findsNothing);
      expect(_state(h).draft.branchCode, 'ZZ');
      await h.teardown(tester);
    });
  });

  group('القفز إلى الصفحة الفرعية الصحيحة', () {
    testWidgets('فشل التحقّق الكامل بسبب الصفحة الأولى وأنت في الثانية يقفز إليها',
        (tester) async {
      final h = await _open(tester, _standalone(currency: 'JOD'));
      h.container.read(firstRunSubPageProvider.notifier).select(1);
      await tester.pump();
      expect(find.byKey(const Key('first_run_currency_JOD')), findsOneWidget);
      await tapKey(tester, 'first_run_next'); // اسم الشركة فارغ (الصفحة 0)
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 1);
      expect(_sub(h), 0);
      expect(_inField('first_run_company_name', find.text(_nameEmpty)),
          findsOneWidget);
      await h.teardown(tester);
    });

    testWidgets('«إنهاء» من المراجعة يقفز لصفحة العملة عند فشل العملة',
        (tester) async {
      final h = await _open(
          tester, _standalone(step: 5, maxStep: 5, name: 'شركة'));
      await tapKey(tester, 'first_run_finish');
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 1);
      expect(_sub(h), 1);
      expect(find.byKey(const Key('first_run_currency_JOD')), findsOneWidget);
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      await h.teardown(tester);
    });

    testWidgets('«إنهاء» من المراجعة يقفز لصفحة الاسم عند فشل الاسم', (tester) async {
      final h = await _open(
          tester, _standalone(step: 5, maxStep: 5, currency: 'JOD'));
      h.container.read(firstRunSubPageProvider.notifier).select(1);
      await tester.pump();
      await tapKey(tester, 'first_run_finish');
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 1);
      expect(_sub(h), 0);
      expect(_inField('first_run_company_name', find.text(_nameEmpty)),
          findsOneWidget);
      await h.teardown(tester);
    });

    testWidgets('الفهرس الفرعي يعود 0 عند تغيّر الخطوة (الشريط)', (tester) async {
      final h = await _open(tester, _standalone(maxStep: 3, name: 'شركة'));
      h.container.read(firstRunSubPageProvider.notifier).select(1);
      await tester.pump();
      expect(_sub(h), 1);
      await tester.tap(find.byKey(const Key('first_run_step_0')));
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 0);
      expect(_sub(h), 0);
      await h.teardown(tester);
    });

    testWidgets('الفهرس الفرعي لا يُحفظ في المسودة', (tester) async {
      final h = await _open(tester, _standalone(name: 'شركة'));
      await tapKey(tester, 'first_run_next');
      expect(_sub(h), 1);
      await tester.pump(const Duration(milliseconds: 100));
      final saved = h.settings.values['setup_draft_v2'] as String;
      final json = jsonDecode(saved) as Map<String, dynamic>;
      // المفاتيحُ هي مفاتيحُ المسودّة نفسُها: لا فهرسَ فرعيّاً مضافاً.
      expect(json.keys.toSet(), _standalone().toJson().keys.toSet());
      expect(json['step'], 1);
      await h.teardown(tester);
    });
  });

  group('المقرّ: المستخدمون صفحتان', () {
    const secrets = FirstRunSecrets(
      adminPassword: 'S3cretPass',
      adminPasswordConfirm: 'S3cretPass',
      developerPassword: 'dev123',
      developerPasswordConfirm: 'dev123',
    );

    testWidgets('العنوانان في الشريط، والمسؤول أولاً ثم مستخدمو الفروع والأوفلاين',
        (tester) async {
      final h = await _open(tester, _hq());
      expect(find.text('المسؤول وكلمة المطوّر'), findsOneWidget);
      expect(find.text('مستخدمو الفروع والأوفلاين'), findsOneWidget);
      expect(find.byKey(const Key('first_run_admin_password')), findsOneWidget);
      expect(find.byKey(const Key('first_run_hq_user_add')), findsNothing);

      // كلمة مرور قصيرة: يبقى في الصفحة الأولى والخطأ عند حقلها.
      await enterKey(tester, 'first_run_admin_password', 'short');
      await tapKey(tester, 'first_run_next');
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 3);
      expect(_sub(h), 0);
      expect(
          _inField('first_run_admin_password', find.textContaining('8 أحرف')),
          findsWidgets);

      h.container
          .read(firstRunControllerProvider.notifier)
          .updateSecrets((_) => secrets);
      await tester.pump();
      await tapKey(tester, 'first_run_next');
      expect(_state(h).draft.step, 3, reason: 'صفحةٌ فرعيّةٌ لا خطوة');
      expect(_sub(h), 1);
      expect(find.byKey(const Key('first_run_hq_user_add')), findsOneWidget);
      expect(find.byKey(const Key('first_run_offline_days')), findsOneWidget);
      expect(find.byKey(const Key('first_run_admin_password')), findsNothing);

      await tapKey(tester, 'first_run_back');
      expect(_sub(h), 0);
      expect(_state(h).draft.step, 3);
      await h.teardown(tester);
    });

    testWidgets('مدّة الأوفلاين بالبطاقات: الاختيار يغيّر المسودّة', (tester) async {
      final h = await _open(tester, _hq());
      h.container
          .read(firstRunControllerProvider.notifier)
          .updateSecrets((_) => secrets);
      h.container.read(firstRunSubPageProvider.notifier).select(1);
      await tester.pump();
      expect(_state(h).draft.offlineDays, 7);
      await tapKey(tester, 'first_run_offline_days_14');
      expect(_state(h).draft.offlineDays, 14);
      await h.teardown(tester);
    });

    testWidgets('خطأ صفّ مستخدم غير مكتمل: القوائم المنسدلة تستقبل الخطأ',
        (tester) async {
      final h = await _open(
        tester,
        _hq(users: const [
          FirstRunUserRow(name: 'س', username: 'u1', rowId: 1),
        ]),
      );
      h.container
          .read(firstRunControllerProvider.notifier)
          .updateSecrets((_) => secrets);
      await tester.pump();
      await tapKey(tester, 'first_run_next'); // → page 1
      await tapKey(tester, 'first_run_next'); // الدور غير مختار
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 3);
      expect(_sub(h), 1);
      // الخطأ داخل حقل الدور نفسه (إطارٌ أحمرُ + سطرٌ) لا في التذييل فقط.
      final role = _inField('first_run_hq_user_role_0', find.byType(InputDecorator));
      expect(tester.widget<InputDecorator>(role.first).decoration.errorText,
          isNotNull);
      await h.teardown(tester);
    });

    testWidgets('مدّة أوفلاين غير صالحة: الخطأ ملتصق ببطاقات المدّة', (tester) async {
      final h = await _open(tester, _hq().copyWith(offlineDays: 5));
      h.container
          .read(firstRunControllerProvider.notifier)
          .updateSecrets((_) => secrets);
      await tester.pump();
      await tapKey(tester, 'first_run_next'); // → page 1 (المسؤول صالح)
      expect(_sub(h), 1);
      await tapKey(tester, 'first_run_next'); // مدّة الأوفلاين
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 3);
      expect(_sub(h), 1);
      expect(
        _inField('first_run_offline_days', find.textContaining('مدة سماح')),
        findsOneWidget,
      );
      await tapKey(tester, 'first_run_offline_days_3');
      expect(
        _inField('first_run_offline_days', find.textContaining('مدة سماح')),
        findsNothing,
      );
      await h.teardown(tester);
    });

    testWidgets('فشل التحقّق الكامل بسبب المسؤول وأنت في الصفحة الثانية يقفز للأولى',
        (tester) async {
      final h = await _open(tester, _hq());
      final ctl = h.container.read(firstRunControllerProvider.notifier);
      ctl.updateSecrets((_) => secrets);
      h.container.read(firstRunSubPageProvider.notifier).select(1);
      await tester.pump();
      ctl.updateSecrets((s) => s.copyWith(adminPasswordConfirm: 'مختلفة'));
      await tester.pump();
      await tapKey(tester, 'first_run_next');
      await tester.pump();
      await tester.pump();
      expect(_state(h).draft.step, 3);
      expect(_sub(h), 0);
      expect(find.byKey(const Key('first_run_admin_password')), findsOneWidget);
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      await h.teardown(tester);
    });
  });
}
