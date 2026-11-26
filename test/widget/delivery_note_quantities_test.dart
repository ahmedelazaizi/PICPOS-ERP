// إذن التسليم — الجلسة A1 (ردّ الشركة الثاني، §05): لا مجموعَ مختلطَ الوحدات،
// «أصناف ضمن الإذن: n من m»، وعمودُ «المتبقي بعد الإذن»، وأسماءُ الأعمدة،
// وحالةٌ نصّيّةٌ بجانب لون المتبقي، ونصُّ «قواعد الإذن».
// الأرقامُ هي أرقامُ لقطتنا (الفاتورة النموذجية SI-0002567) وأرقامُ الشركة.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/real_cairo_font.dart';

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

bool _approveEnabled(WidgetTester tester) => tester
    .widget<ButtonStyleButton>(find.byKey(const Key('delivery_note_issue')))
    .onPressed !=
    null;

Future<void> _pump(WidgetTester tester) =>
    pumpDeliveryForm(tester, initialInvoice: sampleInvoice());

void main() {
  setUpAll(loadRealCairoFont);

  group('الشريط: لا مجموعَ مختلطاً بل عددُ الأصناف', () {
    testWidgets('لا «مجموع المسلَّم الآن» ولا مفتاحُه، ويحوي «3 من 5»', (
      tester,
    ) async {
      await _pump(tester);
      await enterDelivered(tester, 101, '5');
      await enterDelivered(tester, 102, '10');
      await enterDelivered(tester, 104, '1.4');
      expect(find.text('مجموع المسلَّم الآن'), findsNothing);
      expect(find.byKey(const Key('delivery_note_total_value')), findsNothing);
      expect(_text(tester, 'delivery_note_items_count'), contains('3 من 5'));
      expect(
        _text(tester, 'delivery_note_limits_badge'),
        'كل الكميات ضمن الحدود',
      );
    });

    testWidgets('سطرٌ مخالف: «1 سطر مخالف» ولا يُعدّ ضمن الأصناف', (
      tester,
    ) async {
      await _pump(tester);
      await enterDelivered(tester, 101, '5');
      await enterDelivered(tester, 102, '12'); // المتبقي 10
      expect(_text(tester, 'delivery_note_items_count'), contains('1 من 5'));
      expect(_text(tester, 'delivery_note_limits_badge'), '1 سطر مخالف');
    });

    testWidgets('بلا كمّيّات: «0 من 5»', (tester) async {
      await _pump(tester);
      expect(_text(tester, 'delivery_note_items_count'), contains('0 من 5'));
    });

    testWidgets('أكياس + عبوة + متر: كلُّ وحدةٍ على حدة ولا رقمَ يجمعها', (
      tester,
    ) async {
      await _pump(tester);
      await enterDelivered(tester, 101, '5'); // كيس
      await enterDelivered(tester, 102, '10'); // كيس
      await enterDelivered(tester, 103, '4'); // عبوة
      await enterDelivered(tester, 104, '1.4'); // متر
      expect(_text(tester, 'delivery_unit_total_كيس'), 'كيس: 15');
      expect(_text(tester, 'delivery_unit_total_عبوة'), 'عبوة: 4');
      expect(_text(tester, 'delivery_unit_total_متر'), 'متر: 1.4');
      // لا ناتجَ جمعٍ لوحداتٍ مختلفة (5+10+4+1.4 = 20.4 ، 15+4+1.4 = 20.4).
      expect(find.textContaining('20.4'), findsNothing);
    });
  });

  group('«المتبقي بعد الإذن» عمودٌ مستقلّ', () {
    testWidgets('فاتورة 20 / سبق 15 / متبقٍ 5: إدخال 5 ⇒ 0', (tester) async {
      await _pump(tester);
      expect(_text(tester, 'delivery_remaining_after_101'), '5');
      await enterDelivered(tester, 101, '5');
      expect(_text(tester, 'delivery_remaining_after_101'), '0');
      expect(find.byKey(const Key('delivery_error_101')), findsNothing);
    });

    testWidgets('إدخال 6 على متبقٍ 5 ⇒ رفضٌ ورسالةٌ موضعيّةٌ وزرٌّ معطَّل', (
      tester,
    ) async {
      await _pump(tester);
      await enterDelivered(tester, 101, '6');
      expect(find.byKey(const Key('delivery_error_101')), findsOneWidget);
      expect(_text(tester, 'delivery_error_101'), 'أكبر من المتبقي (5)');
      expect(_approveEnabled(tester), isFalse);
      // لا رقمَ سالباً في «بعد الإذن» للمُدخَل المرفوض.
      expect(_text(tester, 'delivery_remaining_after_101'), '—');
    });

    testWidgets('30 / سبق 20 / متبقٍ 10: إدخال 12 ⇒ رفض، و10 ⇒ قبول', (
      tester,
    ) async {
      await _pump(tester);
      await enterDelivered(tester, 102, '12');
      expect(_text(tester, 'delivery_error_102'), 'أكبر من المتبقي (10)');
      expect(_approveEnabled(tester), isFalse);
      await enterDelivered(tester, 102, '10');
      expect(find.byKey(const Key('delivery_error_102')), findsNothing);
      expect(_text(tester, 'delivery_remaining_after_102'), '0');
      expect(_approveEnabled(tester), isTrue);
    });

    testWidgets('2.5 متر / سُلّم 1.1 / متبقٍ 1.4: 1.4 ⇒ 0 و1 ⇒ 0.4', (
      tester,
    ) async {
      await _pump(tester);
      await enterDelivered(tester, 104, '1.4');
      expect(_text(tester, 'delivery_remaining_after_104'), '0');
      expect(find.byKey(const Key('delivery_error_104')), findsNothing);
      await enterDelivered(tester, 104, '1');
      expect(_text(tester, 'delivery_remaining_after_104'), '0.4');
    });

    testWidgets('متبقٍ صفر مع إدخال موجب ⇒ رفض، وسالبٌ ⇒ رفض', (tester) async {
      await _pump(tester);
      await enterDelivered(tester, 105, '1');
      expect(_text(tester, 'delivery_error_105'), 'أكبر من المتبقي (0)');
      expect(_approveEnabled(tester), isFalse);
      await enterDelivered(tester, 103, '-1');
      expect(_text(tester, 'delivery_error_103'), 'لا يقبل قيمةً سالبة');
      await enterDelivered(tester, 105, '0');
      expect(_approveEnabled(tester), isFalse, reason: 'السطرُ 103 ما زال سالباً');
      await enterDelivered(tester, 103, '2');
      expect(_approveEnabled(tester), isTrue);
    });
  });

  group('الأعمدة والحالة النصّيّة وقواعد الإذن', () {
    testWidgets('الأعمدةُ الخمسة بأسمائها الجديدة والقديمةُ غائبة', (
      tester,
    ) async {
      await _pump(tester);
      final header = find.byKey(const Key('delivery_note_table_header'));
      for (final t in const [
        'كمية الفاتورة (بعد المرتجع)',
        'على أذون سابقة',
        'المتبقي قبل الإذن',
        'كمية الإذن',
        'المتبقي بعد الإذن',
      ]) {
        expect(
          find.descendant(of: header, matching: find.text(t)),
          findsOneWidget,
          reason: t,
        );
      }
      for (final old in const ['الكمية المطلوبة', 'الكمية المتبقية']) {
        expect(find.text(old), findsNothing, reason: old);
      }
    });

    testWidgets('المتبقي بنصٍّ جانب اللون: «تم» و«متبقٍ»', (tester) async {
      await _pump(tester);
      expect(_text(tester, 'delivery_remaining_state_105'), 'تم');
      expect(_text(tester, 'delivery_remaining_state_101'), 'متبقٍ');
      await enterDelivered(tester, 101, '5');
      expect(_text(tester, 'delivery_after_state_101'), 'تم');
      await enterDelivered(tester, 102, '4');
      expect(_text(tester, 'delivery_after_state_102'), 'متبقٍ');
    });

    testWidgets('نصُّ «قواعد الإذن» وعدمُ تأثير المخزون والحسابات', (tester) async {
      await _pump(tester);
      final rules = find.byKey(const Key('delivery_note_rules'));
      expect(rules, findsOneWidget);
      final text = _text(tester, 'delivery_note_rules_text');
      expect(text, contains('يُسمح بالتسليم الجزئي'));
      expect(text, contains('تُرفض أي كمية سالبة أو أكبر من المتبقي'));
      expect(text, contains('والإذن المفتوح يحجز كميته'));
      expect(text, contains('لا تعديل بعد الإصدار'));
      expect(text, contains('ولا يتغير المخزون ولا الحسابات'));
    });

    testWidgets('إصدارٌ واحدٌ رئيسيٌّ في الشريط السفلي بلا تكرارٍ علويّ', (
      tester,
    ) async {
      await _pump(tester);
      expect(
        find.byKey(const Key('delivery_note_issue')),
        findsOneWidget,
      );
      expect(find.text('إصدار الإذن'), findsOneWidget);
      expect(find.text('حفظ واعتماد'), findsNothing);
      final bar = tester.getRect(
        find.byKey(const Key('delivery_note_bottom_bar')),
      );
      expect(
        bar.contains(
          tester.getCenter(find.byKey(const Key('delivery_note_issue'))),
        ),
        isTrue,
      );
    });

    testWidgets('الرقمُ «يُولَّد عند الإصدار» ولا رقمَ متوقَّعاً', (tester) async {
      final h = await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      expect(_text(tester, 'delivery_note_number'), 'يُولَّد عند الإصدار');
      expect(find.textContaining('DO-0000874'), findsNothing);
      expect(h.port.calls.contains('peekNoteNumber'), isFalse);
    });
  });
}
