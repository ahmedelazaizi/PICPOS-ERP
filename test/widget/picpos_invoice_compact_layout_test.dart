// التخطيطُ المضغوط للفاتورة (المرحلة ١) — الشكلُ والمقاساتُ والسلوكُ فقط.
//
// المرجع: معاينة المالك المعتمدة `D:\qa\mockups\invoice_layout\index.html`.
// المقيس هنا (بخطّ Cairo الحقيقيّ):
//   • الترويسةُ بصفّين على العريض وثلاثةِ أعمدةٍ حين تضيق **الحاوية** (عرضُ
//     الحاوية لا النافذة — فهي تتبدّل عند طيّ القائمة) ؛ ٨٢٤ ثلاثةٌ و١١٦٦ صفّان.
//   • لا فيضَ عند مقياس الخطّ ١٫٣ على كلّ عروض الحاوية الستّة.
//   • أهدافُ اللمس: ٣٦ مكتبيّاً و٤٤ في وضع اللمس.
//   • آخرُ صنفٍ أُضيف يبقى ظاهراً بعد ٣٠ إضافةً ومؤشَّراً وتركيزُه على كمّيّته.
//   • المسحُ من أيّ حقل (keyboard wedge) يضيف الصنفَ ولا يترك أثراً في الحقل،
//     وباركودٌ مجهولٌ لا يُعترَض.
//   • «معاينة A4» لا تحفظ.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_density.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

import '../helpers/real_cairo_font.dart';

final _products = [
  for (var i = 1; i <= 30; i++)
    PicPosProductOption(
      id: i,
      name: 'صنف رقم $i',
      salePrice: 10.0 + i,
      costPrice: 5,
      taxRate: 14,
      barcode: '${6000 + i}',
    ),
];

class _Calls {
  final saves = <bool>[];
  int previews = 0;
  int cancels = 0;
}

Future<_Calls> _pump(
  WidgetTester tester, {
  required PicPosInvoiceKind kind,
  double containerWidth = 1166,
  double textScale = 1.0,
  bool touch = false,
  List<String>? overflows,
  PicPosInvoiceInitial? initial,
}) async {
  tester.view.physicalSize = const Size(1400, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final calls = _Calls();
  final previous = FlutterError.onError;
  if (overflows != null) {
    FlutterError.onError = (d) {
      final s = d.toString();
      if (s.contains('overflowed')) {
        overflows.add(s
            .split('\n')
            .where((l) => l.contains('overflowed by') || l.contains('.dart:'))
            .take(3)
            .join(' | '));
      }
    };
  }
  try {
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(textDirection: TextDirection.rtl, child: child!),
      ),
      home: Scaffold(
        body: Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            width: containerWidth,
            height: 700,
            child: PicPosInvoiceForm(
              kind: kind,
              touchMode: touch,
              parties: const [PicPosPartyOption(id: 7, name: 'شركة النور')],
              products: _products,
              warehouses: const [
                PicPosWarehouseOption(
                    id: 2, name: 'الرئيسي', branchName: 'الفرع الرئيسي'),
              ],
              costCenters: const [PicPosNamedOption(id: 3, name: 'الإدارة')],
              systemTaxRate: 14,
              invoiceNumberPreview: 'يُولَّد تلقائياً',
              userName: 'محمود',
              initialWarehouseId: 2,
              initial: initial,
              onCancel: () => calls.cancels++,
              onSave: ({
                required partyId,
                required supplierInvoiceNumber,
                required date,
                required subtotal,
                required discount,
                required tax,
                required net,
                required paid,
                required notes,
                required items,
                required warehouseId,
                required costCenterId,
                required paymentMethod,
                required printAfterSave,
                required sourceOrderId,
              }) async =>
                  calls.saves.add(printAfterSave),
              onPreviewA4: kind.isSales
                  ? ({
                      required partyId,
                      required date,
                      required items,
                      required subtotal,
                      required discount,
                      required tax,
                      required net,
                      required paid,
                      required notes,
                    }) async =>
                        calls.previews++
                  : null,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  } finally {
    if (overflows != null) FlutterError.onError = previous;
  }
  return calls;
}

Future<void> _add(WidgetTester tester, String code) async {
  await tester.enterText(find.byKey(quickAddSearchKey), code);
  await tester.tap(find.text('إضافة'));
  await tester.pumpAndSettle();
}

/// يحاكي ماسحاً (keyboard wedge): حروفٌ بلا فاصل ثمّ Enter، والحروفُ تصل
/// الحقلَ المركَّز كما يفعل النظامُ (حدثُ مفتاحٍ + إدخالُ نصّ).
Future<void> _wedgeScan(WidgetTester tester, String code) async {
  const digits = {
    '0': LogicalKeyboardKey.digit0,
    '1': LogicalKeyboardKey.digit1,
    '2': LogicalKeyboardKey.digit2,
    '3': LogicalKeyboardKey.digit3,
    '4': LogicalKeyboardKey.digit4,
    '5': LogicalKeyboardKey.digit5,
    '6': LogicalKeyboardKey.digit6,
    '7': LogicalKeyboardKey.digit7,
    '8': LogicalKeyboardKey.digit8,
    '9': LogicalKeyboardKey.digit9,
  };
  var typed = '';
  final editable = tester.state<EditableTextState>(
    find.byWidgetPredicate((w) => w is EditableText && w.focusNode.hasFocus),
  );
  final base = editable.widget.controller.text;
  for (final ch in code.split('')) {
    await tester.sendKeyDownEvent(digits[ch]!, character: ch);
    typed += ch;
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: base + typed,
      selection: TextSelection.collapsed(offset: (base + typed).length),
    ));
    await tester.sendKeyUpEvent(digits[ch]!);
  }
  await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  // العناصرُ المحاسبيّة هنا من «الكاملة»؛ والافتراضيُّ في الاختبارات «لايت».
  EffectiveEdition.debugOverride = 'full';
  setUp(() => EffectiveEdition.debugOverride = 'full');
  tearDown(() => EffectiveEdition.debugOverride = null);
  setUpAll(loadRealCairoFont);

  group('رموزُ الكثافة', () {
    test('٣٦ مكتبيّاً و٤٤ للمس وخطٌّ ١٣ للخانات (كالقائمة الجانبية)', () {
      expect(PicPosInvoiceDensity.compact.fieldHeight, 36);
      expect(PicPosInvoiceDensity.compact.buttonHeight, 36);
      expect(PicPosInvoiceDensity.compact.fieldText, 13);
      expect(PicPosInvoiceDensity.compact.button, 13);
      expect(PicPosInvoiceDensity.touch.fieldHeight, 44);
      expect(PicPosInvoiceDensity.touch.buttonHeight, 44);
      expect(PicPosInvoiceDensity.of(touchMode: true).fieldHeight, 44);
      expect(PicPosInvoiceDensity.of(touchMode: false).fieldHeight, 36);
    });

    test('مقياسُ الخطّ ١٫٣: الارتفاعاتُ ×١٫٢١ فيبقى الهدفُ ≥ ٤٣٫٦', () {
      final h = PicPosInvoiceDensity.compact.fieldHeightAt(1.3);
      expect(h, closeTo(36 * 1.21, 0.001));
      expect(h, greaterThanOrEqualTo(43.5));
      expect(PicPosInvoiceDensity.compact.fieldHeightAt(1.0), 36);
    });

    test('نقطةُ تحوّل الترويسة ١٠٤٠ وتتضاعف بنسبة الخطّ', () {
      expect(picPosHeaderIsThreeColumns(1039, 1.0), isTrue);
      expect(picPosHeaderIsThreeColumns(1040, 1.0), isFalse);
      expect(picPosHeaderIsThreeColumns(1310, 1.3), isTrue);
    });

    testWidgets('زرُّ الاعتماد ≥ ٣٦ مكتبيّاً و≥ ٤٤ في وضع اللمس',
        (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales);
      final h =
          tester.getSize(find.byKey(const Key('picpos_invoice_approve'))).height;
      expect(h, greaterThanOrEqualTo(36));
      expect(h, lessThan(44), reason: 'المضغوطُ لا يبقى على ٤٤ القديمة');
      await _pump(tester, kind: PicPosInvoiceKind.sales, touch: true);
      expect(
          tester.getSize(find.byKey(const Key('picpos_invoice_approve'))).height,
          greaterThanOrEqualTo(44));
    });
  });

  // B-W1: التصميم B (B4) استبدل صفَّي الترويسة/ثلاثةَ أعمدتها بعمودِ مستندٍ
  // جانبيٍّ ٢٧٦ (٢٣٢ دون ١٠٠٠) بجانب البنود.
  group('عمودُ المستند يتبع عرضَ الحاوية', () {
    for (final kind in PicPosInvoiceKind.values) {
      testWidgets('${kind.name}: ١١٦٦ و١٣١٠ و١٣٦٦ عمودٌ ٢٧٦، ٨٢٤ عمودٌ ٢٣٢',
          (tester) async {
        for (final (w, side) in [(1166.0, 276), (1310.0, 276), (1366.0, 276), (824.0, 232)]) {
          await _pump(tester, kind: kind, containerWidth: w);
          final card =
              tester.getRect(find.byKey(const Key('picpos_invoice_header_card')));
          final lines =
              tester.getRect(find.byKey(const Key('picpos_invoice_scroll')));
          expect(card.width, side, reason: 'عرض $w');
          expect(card.left, greaterThan(lines.right), reason: 'عرض $w');
        }
      });
    }
    testWidgets('أسماءُ الحقول العربيّة كما في التصميم', (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales);
      for (final label in [
        'العميل',
        'الفرع',
        'المخزن',
        'مركز التكلفة',
        'رقم الفاتورة',
        'التاريخ والوقت',
        'البائع',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      // رقمُ الفاتورة مقفولٌ «يُولَّد تلقائياً».
      expect(find.text('يُولَّد تلقائياً'), findsWidgets);
      // المشتريات: مكانُ البائع يحمل «رقم فاتورة المورد» ومركزُ الكلفة حرّ.
      await _pump(tester, kind: PicPosInvoiceKind.purchase);
      expect(find.text('رقم فاتورة المورد'), findsOneWidget);
      expect(find.text('مركز التكلفة'), findsWidgets);
    });
  });

  group('مقياس الخطّ ١٫٣ بلا فيض', () {
    const widths = [824.0, 968.0, 1166.0, 1310.0, 1366.0];
    for (final kind in PicPosInvoiceKind.values) {
      for (final w in widths) {
        testWidgets('${kind.name} حاوية ${w.toInt()}', (tester) async {
          final overflows = <String>[];
          await _pump(tester,
              kind: kind,
              containerWidth: w,
              textScale: 1.3,
              overflows: overflows,
              initial: const PicPosInvoiceInitial(
                partyId: 7,
                warehouseId: 2,
                lines: [
                  PicPosInvoiceLine(
                    productId: 1,
                    productName: 'صنف رقم 1',
                    quantity: 2,
                    unitPrice: 11,
                  ),
                ],
              ));
          expect(overflows, isEmpty, reason: overflows.join('\n'));
        });
      }
    }

    testWidgets('جدولُ ٨٢٤×١٫٣ يتمرّر أفقيّاً داخل بطاقته فقط', (tester) async {
      await _pump(tester,
          kind: PicPosInvoiceKind.purchase,
          containerWidth: 824,
          textScale: 1.3,
          initial: const PicPosInvoiceInitial(partyId: 7, warehouseId: 2, lines: [
            PicPosInvoiceLine(
                productId: 1, productName: 'صنف رقم 1', quantity: 1, unitPrice: 5),
          ]));
      expect(find.byKey(const Key('picpos_lines_hscroll')), findsOneWidget);
    });

    testWidgets('على ١٣٦٦ بخطّ ١٫٠ لا تمريرَ أفقيّاً ولا تمريرَ مع عمود المستند',
        (tester) async {
      await _pump(tester,
          kind: PicPosInvoiceKind.purchase,
          containerWidth: 1366,
          initial: const PicPosInvoiceInitial(partyId: 7, warehouseId: 2, lines: [
            PicPosInvoiceLine(
                productId: 1, productName: 'صنف رقم 1', quantity: 1, unitPrice: 5),
          ]));
      expect(find.byKey(const Key('picpos_lines_hscroll')), findsNothing);
      // B-W1: عمودُ المستند (٢٧٦) يضيّق الجدول فتُدمَج الوحدةُ شارةً في خانة
      // الصنف كما في التصميم B.
      expect(find.byKey(const Key('picpos_line_unit_chip_1')), findsOneWidget);
    });
  });

  group('آخرُ صنفٍ أُضيف', () {
    testWidgets('يُؤشَّر ويبقى ظاهراً بعد ٣٠ إضافةً وتركيزُه على كمّيّته',
        (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales);
      for (var i = 1; i <= 30; i++) {
        await _add(tester, '${6000 + i}');
        final list = tester.getRect(find.byKey(const Key('picpos_lines_list')));
        final row = tester.getRect(find.byKey(ValueKey('picpos_line_row_$i')));
        expect(row.top, greaterThanOrEqualTo(list.top - 1),
            reason: 'الصنف $i فوق إطار الجدول');
        expect(row.bottom, lessThanOrEqualTo(list.bottom + 1),
            reason: 'الصنف $i تحت إطار الجدول (لم يُمرَّر إليه)');
      }
      // الوسمُ على السطر الأخير وحدَه.
      expect(find.byKey(const Key('picpos_last_added_tag')), findsOneWidget);
      // والتركيزُ على حقل كمّيّته.
      final qty = tester.widget<EditableText>(find.descendant(
        of: find.byKey(const ValueKey('qty_30')),
        matching: find.byType(EditableText),
      ));
      expect(qty.focusNode.hasFocus, isTrue);
    });

    testWidgets('الصنفُ المكرَّر يزيد كمّيّةَ سطره ويُؤشَّر هو', (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales);
      await _add(tester, '6001');
      await _add(tester, '6002');
      await _add(tester, '6001');
      expect(find.byKey(const ValueKey('picpos_line_row_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('picpos_line_row_2')), findsOneWidget);
      final qty = tester.widget<EditableText>(find.descendant(
        of: find.byKey(const ValueKey('qty_1')),
        matching: find.byType(EditableText),
      ));
      expect(qty.controller.text, '2');
      expect(qty.focusNode.hasFocus, isTrue);
    });
  });

  group('المسحُ من أيّ حقل', () {
    testWidgets('من حقل كمّيّة سطرٍ قائم: يُضاف الصنفُ والحقلُ كما كان',
        (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales);
      await _add(tester, '6001'); // التركيزُ الآن على كمّيّته (القيمة ١).
      expect(find.byKey(const ValueKey('picpos_line_row_2')), findsNothing);

      await _wedgeScan(tester, '6002');

      expect(find.byKey(const ValueKey('picpos_line_row_2')), findsOneWidget,
          reason: 'الماسحُ من حقل الكمّيّة لم يُضِف الصنف');
      final qty1 = tester.widget<EditableText>(find.descendant(
        of: find.byKey(const ValueKey('qty_1')),
        matching: find.byType(EditableText),
      ));
      expect(qty1.controller.text, '1',
          reason: 'حروفُ الباركود تسرّبت إلى كمّيّة السطر الأول');
    });

    testWidgets('باركودٌ مجهولٌ لا يُعترَض ولا يُضيف شيئاً', (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales);
      await _add(tester, '6001');
      await _wedgeScan(tester, '99999');
      expect(find.byKey(const ValueKey('picpos_line_row_2')), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('الكتابةُ العاديّةُ في حقل الكمّيّة لا تتأثّر', (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales);
      await _add(tester, '6001');
      await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('qty_1')),
            matching: find.byType(EditableText),
          ),
          '6002'); // نفسُ رقم باركود صنفٍ — لكنّه إدخالُ نصٍّ لا دفعةُ مفاتيح.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('picpos_line_row_2')), findsNothing);
    });
  });

  group('معاينة A4', () {
    testWidgets('تفتح المعاينة ولا تحفظ شيئاً', (tester) async {
      final calls = await _pump(tester, kind: PicPosInvoiceKind.sales);
      await _add(tester, '6001');
      await tester.tap(find.byKey(const Key('picpos_invoice_preview_a4')));
      await tester.pumpAndSettle();
      expect(calls.previews, 1);
      expect(calls.saves, isEmpty, reason: 'المعاينةُ يجب ألّا تحفظ');
    });
  });
}
