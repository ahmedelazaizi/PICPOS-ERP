// إذن التسليم — الجلسة A3 (ردّ الشركة الثاني §06-أ): لوحةُ المفاتيح والتركيز
// والماسح، وعنوانُ الجدول الثابتُ مع 100 سطر، والتمريرُ الأفقيُّ الظاهر عند
// 824، والمقاساتُ 824/1024/1366 × مقياس 1.0/1.25/1.5 بلا فيض.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/delivery_note_harness.dart';
import '../helpers/real_cairo_font.dart';

bool _focused(WidgetTester tester, int itemId) => tester
    .widget<TextField>(find.byKey(Key('delivery_delivered_$itemId')))
    .focusNode!
    .hasFocus;

int? _focusedItem(WidgetTester tester, Iterable<int> ids) {
  for (final id in ids) {
    if (_focused(tester, id)) return id;
  }
  return null;
}

const _five = [101, 102, 103, 104, 105];

void main() {
  setUpAll(loadRealCairoFont);

  group('لوحة المفاتيح', () {
    testWidgets('مجموعةُ تنقّلٍ بترتيبٍ يميناً ليساراً', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      final group = tester.widget<FocusTraversalGroup>(
        find.byKey(const Key('delivery_note_focus_group')),
      );
      expect(group.policy, isA<ReadingOrderTraversalPolicy>());
      final dir = Directionality.of(
        tester.element(find.byKey(const Key('delivery_note_focus_group'))),
      );
      expect(dir, TextDirection.rtl);
    });

    testWidgets('Enter ينقل التركيز بين خمسة أسطر ثمّ يبقى في الأخير', (
      tester,
    ) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await tester.tap(find.byKey(const Key('delivery_delivered_101')));
      await tester.pump();
      expect(_focusedItem(tester, _five), 101);
      for (final next in [102, 103, 104, 105]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(_focusedItem(tester, _five), next, reason: 'Enter ⇒ $next');
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(_focusedItem(tester, _five), 105, reason: 'آخرُ سطر');
    });

    testWidgets('السهمُ ↓ للتالي والسهمُ ↑ للسابق', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await tester.tap(find.byKey(const Key('delivery_delivered_102')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_focusedItem(tester, _five), 103);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(_focusedItem(tester, _five), 104);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(_focusedItem(tester, _five), 103);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(_focusedItem(tester, _five), 101, reason: 'أوّلُ سطر');
    });

    testWidgets('الكتابةُ بعد الانتقال تستبدل القيمةَ السابقة (تحديدٌ كامل)', (
      tester,
    ) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      await enterDelivered(tester, 102, '7');
      await tester.tap(find.byKey(const Key('delivery_delivered_101')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      final c = tester
          .widget<TextField>(find.byKey(const Key('delivery_delivered_102')))
          .controller!;
      expect(c.selection.start, 0);
      expect(c.selection.end, c.text.length);
    });

    testWidgets('الماسحُ ينقل التركيزَ إلى سطره ويزيد مسلَّمَه', (tester) async {
      await pumpDeliveryForm(tester, initialInvoice: sampleInvoice());
      // التركيزُ على حقلٍ آخر (عنوان التسليم) حين يمسح الموظفُ الباركود 6003.
      await tester.tap(find.byKey(const Key('delivery_note_address')));
      await tester.pump();
      const digits = [
        LogicalKeyboardKey.digit0,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit9,
      ];
      for (final ch in '6003'.split('')) {
        final key = digits[int.parse(ch)];
        await simulateKeyDownEvent(key, character: ch);
        await simulateKeyUpEvent(key);
      }
      await simulateKeyDownEvent(LogicalKeyboardKey.enter);
      await simulateKeyUpEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('delivery_delivered_103')))
            .controller!
            .text,
        '1',
      );
      expect(_focused(tester, 103), isTrue, reason: 'التركيزُ على سطر الصنف');
      // ولم يبقَ من الباركود أثرٌ في الحقل الذي كان مركَّزاً.
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('delivery_note_address')))
            .controller!
            .text,
        isEmpty,
      );
    });
  });

  group('100 سطر', () {
    testWidgets('العنوانُ والشريطُ وزرُّ الاعتماد ظاهرةٌ بعد التمرير للأسفل', (
      tester,
    ) async {
      final overflows = <String>[];
      await pumpDeliveryForm(
        tester,
        initialInvoice: bigInvoice(100),
        overflows: overflows,
      );
      // يُدفَع الجدولُ إلى الظهور في صفحة الإذن.
      await tester.ensureVisible(
        find.byKey(const Key('delivery_note_table_header')),
      );
      await tester.pumpAndSettle();
      final window = tester.view.physicalSize;
      final headerBefore = tester.getRect(
        find.byKey(const Key('delivery_note_table_header')),
      );
      expect(headerBefore.top, greaterThanOrEqualTo(0));
      expect(headerBefore.bottom, lessThanOrEqualTo(window.height));

      // تمريرُ أسطر الجدول إلى آخرها.
      final list = find.byKey(const Key('delivery_note_rows_list'));
      expect(list, findsOneWidget);
      for (var i = 0; i < 40; i++) {
        await tester.drag(list, const Offset(0, -2000));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      final headerAfter = tester.getRect(
        find.byKey(const Key('delivery_note_table_header')),
      );
      expect(headerAfter.top, headerBefore.top, reason: 'العنوانُ ثابت');
      // آخرُ سطرٍ صار ظاهراً داخل النافذة.
      final last = tester.getRect(find.byKey(const Key('delivery_note_row_1100')));
      expect(last.bottom, lessThanOrEqualTo(window.height));
      expect(last.top, greaterThanOrEqualTo(headerAfter.bottom - 1));

      // الشريطُ وزرُّ الاعتماد داخل الشاشة.
      final bar = tester.getRect(
        find.byKey(const Key('delivery_note_bottom_bar')),
      );
      expect(bar.bottom, lessThanOrEqualTo(window.height + .5));
      final approve = tester.getRect(
        find.byKey(const Key('delivery_note_approve')),
      );
      expect(bar.contains(approve.center), isTrue);
      expect(
        find
            .byKey(const Key('delivery_note_items_count'))
            .evaluate()
            .isNotEmpty,
        isTrue,
      );
      expect(overflows, isEmpty, reason: overflows.join('\n'));
    });

    testWidgets('إدخالُ كمّيّاتٍ في 100 سطر والعدّادُ «100 من 100»', (
      tester,
    ) async {
      await pumpDeliveryForm(tester, initialInvoice: bigInvoice(100));
      await tester.tap(find.byKey(const Key('delivery_note_deliver_all')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('delivery_note_items_count')))
            .data,
        contains('100 من 100'),
      );
    });
  });

  group('المقاسات × مقياس الخطّ', () {
    for (final width in [824.0, 1024.0, 1366.0]) {
      for (final scale in [1.0, 1.25, 1.5]) {
        testWidgets('عرض $width ومقياس $scale بلا فيض والاعتمادُ ظاهر', (
          tester,
        ) async {
          final overflows = <String>[];
          await pumpDeliveryForm(
            tester,
            width: width,
            textScale: scale,
            initialInvoice: sampleInvoice(),
            overflows: overflows,
          );
          await enterDelivered(tester, 102, '11'); // يُظهر رسالةَ الخطأ
          expect(overflows, isEmpty, reason: overflows.join('\n'));
          expect(tester.takeException(), isNull);
          final bar = tester.getRect(
            find.byKey(const Key('delivery_note_bottom_bar')),
          );
          expect(bar.bottom, lessThanOrEqualTo(760.5));
          expect(bar.left, greaterThanOrEqualTo(-.5));
          expect(bar.right, lessThanOrEqualTo(width + .5));
          final approve = tester.getRect(
            find.byKey(const Key('delivery_note_approve')),
          );
          expect(bar.contains(approve.center), isTrue);
          expect(approve.right, lessThanOrEqualTo(width + .5));
          expect(approve.left, greaterThanOrEqualTo(-.5));
          // الشريطُ لا يلتهم الصفحة: لا يزيد على نصف النافذة.
          expect(bar.height, lessThan(760 * .5), reason: 'ارتفاعُ الشريط');
        });
      }
    }

    testWidgets('عند 824: شريطُ تمريرٍ أفقيٌّ ظاهرٌ دائماً للجدول', (
      tester,
    ) async {
      await pumpDeliveryForm(
        tester,
        width: 824,
        initialInvoice: sampleInvoice(),
      );
      expect(
        find.byKey(const Key('delivery_note_table_hscroll')),
        findsOneWidget,
      );
      final bar = tester.widget<Scrollbar>(
        find.byKey(const Key('delivery_note_table_scrollbar')),
      );
      expect(bar.thumbVisibility, isTrue);
    });

    testWidgets('عند 1366 لا حاجةَ لتمريرٍ أفقيّ', (tester) async {
      await pumpDeliveryForm(
        tester,
        width: 1366,
        initialInvoice: sampleInvoice(),
      );
      expect(
        find.byKey(const Key('delivery_note_table_hscroll')),
        findsNothing,
      );
    });

    testWidgets('عند 824 × 1.5: آخرُ عمودٍ يظهر بعد التمرير الأفقيّ', (
      tester,
    ) async {
      await pumpDeliveryForm(
        tester,
        width: 824,
        textScale: 1.5,
        initialInvoice: sampleInvoice(),
      );
      final scroller = find.byKey(const Key('delivery_note_table_hscroll'));
      expect(scroller, findsOneWidget);
      final view = tester.getRect(scroller);
      // «المتبقي بعد الإذن» يُبلَغ بالتمرير الأفقيّ ولا يبقى مقصوصاً.
      await tester.ensureVisible(
        find.byKey(const Key('delivery_remaining_after_101')),
      );
      await tester.pumpAndSettle();
      final after = tester.getRect(
        find.byKey(const Key('delivery_remaining_after_101')),
      );
      // «المتبقي بعد الإذن» (آخرُ عمودٍ منطقيّاً) داخل منفذ الجدول بعد التمرير.
      expect(after.left, greaterThanOrEqualTo(view.left - .5));
      expect(after.right, lessThanOrEqualTo(view.right + .5));
    });
  });
}
