// WIZ-6: إصلاحاتُ العيوب البصرية في معالج «إعداد البدء» — اختباراتُ ودجت صغيرة:
// الترويسة على الطرف، تباينُ الداكن ≥ 4.5، لوحُ الشعار، بانرُ الفشل المثبَّت،
// مسارُ قاعدة البيانات، الوصفُ الفارغ، عدمُ تكرار الرسالة، التدرّجُ، وعدمُ ازدواج الملاحظة.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_choice_card.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_contrast.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_failure_banner.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_header.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_path_text.dart';
import 'package:picpos_erp/presentation/screens/first_run/widgets/first_run_scroll_area.dart';

import 'first_run_test_kit.dart';

const _pack = 'الباقة تضبط الأقسام الظاهرة، ويمكن تعديلها لاحقًا من الإعدادات.';

Color _fg(WidgetTester tester, String key) {
  final b = tester.widget<FilledButton>(find.byKey(Key(key)));
  return b.style!.foregroundColor!.resolve(<WidgetState>{})!;
}

Color _bg(WidgetTester tester, String key) {
  final b = tester.widget<FilledButton>(find.byKey(Key(key)));
  return b.style!.backgroundColor!.resolve(<WidgetState>{})!;
}

/// يفشل الإنهاء (مستقل) ثم يعود إلى المراجعة بعد النقر على «إنهاء».
Future<FirstRunHarness> _failedReview(WidgetTester tester) async {
  final persistence = RecordingPersistence()..failOnKey = 'tax_enabled';
  final h = FirstRunHarness(settings: MemorySettings(), persistence: persistence);
  await h.pump(tester);
  await fillStandaloneUntilReview(tester);
  await tapKey(tester, 'first_run_finish');
  await tester.pump(const Duration(milliseconds: 80));
  await tester.pumpAndSettle();
  return h;
}

void main() {
  setUpAll(loadEnglishCatalog);
  tearDown(() => useLocale(english: false));

  group('الترويسة', () {
    testWidgets('العدّاد وزر الدليل على الطرف لا في الوسط', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      final header = tester.getRect(find.byType(FirstRunHeader));
      final guide = tester.getRect(find.byKey(const Key('first_run_guide')));
      final counter =
          tester.getRect(find.byKey(const Key('first_run_step_counter')));
      final path = tester.getRect(find.byKey(const Key('first_run_header_path')));
      // RTL: الدليل عند الطرف الأيسر بحشوة الترويسة (24) لا يتجاوزها كثيراً.
      expect(guide.left - header.left, lessThanOrEqualTo(26));
      expect(counter.left - guide.right, lessThanOrEqualTo(10));
      // المسار بجانب العنوان على الطرف المقابل، لا يتراكب مع العدّاد.
      expect(path.left, greaterThanOrEqualTo(counter.right - 1));
      await h.teardown(tester);
    });

    testWidgets('لوح أبيض خلف الشعار في الداكن فقط', (tester) async {
      useLocale(english: false);
      final light = FirstRunHarness();
      await light.pump(tester);
      expect(find.byKey(const Key('first_run_logo')), findsOneWidget);
      expect(find.byKey(const Key('first_run_logo_plate')), findsNothing);
      await light.teardown(tester);

      final dark = FirstRunHarness();
      await dark.pump(tester, dark: true);
      expect(find.byKey(const Key('first_run_logo_plate')), findsOneWidget);
      final plate = tester.widget<Container>(
        find.byKey(const Key('first_run_logo_plate')),
      );
      expect((plate.decoration! as BoxDecoration).color, Colors.white);
      await dark.teardown(tester);
    });
  });

  group('التباين', () {
    testWidgets('الداكن: «التالي» وشارة الخطوة ≥ 4.5:1', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester, dark: true);
      final next = firstRunContrastRatio(
        _fg(tester, 'first_run_next'),
        _bg(tester, 'first_run_next'),
      );
      expect(next, greaterThanOrEqualTo(4.5), reason: 'next=$next');

      final label = find.descendant(
        of: find.byKey(const Key('first_run_step_0')),
        matching: find.text('1'),
      );
      final text = tester.widget<Text>(label);
      final badge = tester.widget<Container>(
        find
            .ancestor(of: label, matching: find.byType(Container))
            .first,
      );
      final fill = (badge.decoration! as BoxDecoration).color!;
      final badgeRatio = firstRunContrastRatio(
        text.style!.color!,
        fill.withValues(alpha: 1),
      );
      expect(badgeRatio, greaterThanOrEqualTo(4.5), reason: 'badge=$badgeRatio');
      await h.teardown(tester);
    });

    testWidgets('الفاتح لا يتغيّر: لون الثيم نفسه', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      final ctx = tester.element(find.byKey(const Key('first_run_next')));
      expect(_fg(tester, 'first_run_next'), Theme.of(ctx).colorScheme.onPrimary);
      await h.teardown(tester);
    });

    test('firstRunContrastRatio: أبيض/أسود 21 وأبيض/أبيض 1', () {
      expect(
        firstRunContrastRatio(Colors.white, Colors.black),
        closeTo(21, 0.01),
      );
      expect(firstRunContrastRatio(Colors.white, Colors.white), 1);
    });
  });

  group('فشل الإنهاء', () {
    testWidgets('البانر ظاهرٌ على 1366×768 دون تمرير وبرسالةٍ عربية', (tester) async {
      useLocale(english: false);
      final h = await _failedReview(tester);
      final banner = find.byKey(const Key('first_run_failure'));
      expect(banner, findsOneWidget);
      // خارج المنطقة الممرَّرة: لا SingleChildScrollView فوقه.
      expect(
        find.ancestor(of: banner, matching: find.byType(SingleChildScrollView)),
        findsNothing,
      );
      final r = tester.getRect(banner);
      final view = tester.view.physicalSize;
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.bottom, lessThanOrEqualTo(view.height));
      final next = tester.getRect(find.byKey(const Key('first_run_finish')));
      expect(r.bottom, lessThanOrEqualTo(next.top), reason: 'فوق التذييل');
      // لا استثناءَ خامّاً بالإنجليزية.
      expect(find.textContaining('Bad state'), findsNothing);
      expect(find.textContaining('disk full'), findsNothing);
      final body = find.descendant(of: banner, matching: find.byType(Text));
      final joined = tester
          .widgetList<Text>(body)
          .map((t) => t.data ?? '')
          .join(' ');
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(joined), isTrue);
      await h.teardown(tester);
    });

    testWidgets('زر «إعادة المحاولة» بأيقونة تحديث لا ✓', (tester) async {
      useLocale(english: false);
      final h = await _failedReview(tester);
      final icons = find.descendant(
        of: find.byKey(const Key('first_run_finish')),
        matching: find.byType(Icon),
      );
      final data = tester.widgetList<Icon>(icons).map((i) => i.icon).toList();
      expect(data, contains(Icons.refresh));
      expect(data, isNot(contains(Icons.check_circle_outline)));
      await h.teardown(tester);
    });

    test('السبب: الرسالةُ الجاهزة تبقى بلا غلافها، والخامُ لا يُعرَض', () {
      useLocale(english: false);
      expect(
        firstRunFailureBody('Bad state: اختر فرع هذا الجهاز أولًا.'),
        'اختر فرع هذا الجهاز أولًا.',
      );
      expect(
        firstRunFailureBody('SqliteException(19): UNIQUE constraint failed'),
        'تعذّر إتمام العملية بسبب تعارض في البيانات.',
      );
      // خطأٌ برمجيٌّ بلا غلافٍ ولا كلمةِ «Error» لا يتسرّب للواجهة العربيّة.
      expect(
        firstRunFailureBody('Null check operator used on a null value'),
        'حدث خطأ غير متوقّع. حاول مرة أخرى.',
      );
    });

    test('الإنجليزية: المترجَمُ سلفاً يبقى، والخامُ يُترجَم لا يُعرَّب', () {
      useLocale(english: true);
      const ready = 'Could not save the setup. The app was not closed; try again.';
      expect(firstRunFailureBody(ready), ready);
      expect(
        firstRunFailureBody('Bad state: disk full'),
        'An unexpected error occurred. Try again.',
      );
    });
  });

  group('مسار قاعدة البيانات', () {
    test('fit: القصّ من الوسط يُبقي اسم الملف والبداية', () {
      const style = TextStyle(fontSize: 13);
      const long =
          r'C:\Users\Administrator\AppData\Roaming\PicPos Data\picpos_lite.db';
      final out = FirstRunPathText.fit(long, 400, style, TextScaler.noScaling);
      expect(out, startsWith(r'C:\'));
      expect(out, endsWith('picpos_lite.db'));
      expect(out, contains('…'));
      final p = TextPainter(
        text: TextSpan(text: out, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(p.width, lessThanOrEqualTo(400));
      expect(
        FirstRunPathText.fit(r'C:\a\b.db', 400, style, TextScaler.noScaling),
        r'C:\a\b.db',
      );
    });

    testWidgets('على 1366 سطرٌ واحدٌ لا يلتفّ واسمُ الملف سليم', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness(
        probe: FakeProbe(),
      );
      await h.pump(tester);
      await fillStandaloneUntilReview(tester);
      final v = find.byKey(const Key('first_run_path_value'));
      expect(v, findsOneWidget);
      expect(tester.getSize(v).height, lessThan(24), reason: 'سطر واحد');
      final text = tester.widget<Text>(v).data!;
      expect(text, endsWith('picpos_lite.db'));
      expect(text, isNot('C:'));
      await h.teardown(tester);
    });
  });

  group('بطاقة الاختيار', () {
    testWidgets('الوصف الفارغ لا يحجز سطراً', (tester) async {
      Future<Size> heightWith(String sub) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  width: 400,
                  child: FirstRunChoiceCard(
                    key: ValueKey('c$sub'),
                    icon: Icons.restaurant,
                    title: 'عنوان',
                    subtitle: sub,
                    selected: false,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        return tester.getSize(find.byType(FirstRunChoiceCard));
      }

      final empty = await heightWith('');
      final full = await heightWith('وصف');
      expect(full.height - empty.height, greaterThanOrEqualTo(16));
      await heightWith('');
      expect(find.byType(Text), findsOneWidget);
    });
  });

  group('تكرار الرسالة', () {
    testWidgets('التلميح بجانب «التالي» لا يظهر مع بانر الخطأ', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      await tapKey(tester, 'first_run_next'); // mode → company
      expect(find.byKey(const Key('first_run_blocked_hint')), findsOneWidget);
      expect(find.byKey(const Key('first_run_error')), findsNothing);
      await tapKey(tester, 'first_run_next');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      expect(find.byKey(const Key('first_run_blocked_hint')), findsNothing);
      await h.teardown(tester);
    });

    testWidgets('خطأ تهيئة PostgreSQL يظهر تفصيلُه مرةً واحدة', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      h.provisioning.provisionError = 'password authentication failed';
      await h.pump(tester);
      await tapKey(tester, 'first_run_path_hq');
      await tapKey(tester, 'first_run_next');
      await tapKey(tester, 'first_run_pack_pos');
      await enterKey(tester, 'first_run_company_name', 'شركة');
      await tapKey(tester, 'first_run_next');
      await tapKey(tester, 'first_run_currency_EGP');
      await tapKey(tester, 'first_run_next'); // → storage
      await tapKey(tester, 'first_run_pg_provision');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('first_run_pg_error')), findsOneWidget);
      // TABS-2: يُعرَض مفهوماً لا بنصِّ المكتبة، ومرّةً واحدةً كما كان.
      expect(find.textContaining('اسم المستخدم أو كلمة المرور غير صحيحة.'),
          findsOneWidget);
      expect(find.textContaining('password authentication failed'),
          findsNothing);
      await h.teardown(tester);
    });

    testWidgets('نصّ المساعدة يختفي عند خطأ الحقل نفسه', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      await tapKey(tester, 'first_run_next');
      await tapKey(tester, 'first_run_pack_pos');
      await enterKey(tester, 'first_run_company_name', 'شركة الأمل');
      await tapKey(tester, 'first_run_next');
      await tapKey(tester, 'first_run_currency_JOD');
      await tapKey(tester, 'first_run_next');
      await tapKey(tester, 'first_run_next'); // → users
      expect(find.byKey(const Key('first_run_password_hint')), findsOneWidget);
      await enterKey(tester, 'first_run_admin_password', 'abc');
      await enterKey(tester, 'first_run_admin_password_confirm', 'abc');
      await tapKey(tester, 'first_run_next');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('first_run_error')), findsOneWidget);
      expect(find.byKey(const Key('first_run_password_hint')), findsNothing);
      await h.teardown(tester);
    });
  });

  group('تدرّج التمرير', () {
    testWidgets('يظهر حين يبقى محتوىً تحت الحافة ويزول عند القاع', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester);
      await tapKey(tester, 'first_run_next'); // company p1 (طويلة على 1366)
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('first_run_scroll_fade')), findsOneWidget);
      final area = find.descendant(
        of: find.byType(FirstRunScrollArea),
        matching: find.byType(Scrollable),
      );
      await tester.drag(area.first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('first_run_scroll_fade')), findsNothing);
      await h.teardown(tester);
    });
  });

  group('ازدواج الملاحظة', () {
    testWidgets('نصّ الباقة مرة واحدة على 1920', (tester) async {
      useLocale(english: false);
      final h = FirstRunHarness();
      await h.pump(tester, size: const Size(1920, 1080));
      await tapKey(tester, 'first_run_next');
      await tester.pumpAndSettle();
      expect(find.text(_pack), findsOneWidget);
      await h.teardown(tester);
    });
  });
}
