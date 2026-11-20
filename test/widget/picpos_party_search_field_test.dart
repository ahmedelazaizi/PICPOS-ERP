// S4.3 — خانة العميل/المورد في ترويسة فاتورة PicPos: بحثٌ نصيٌّ لا قائمةٌ
// منسدلة، ورقمُ الموبايل ظاهرٌ كاملاً بخطٍّ مقروء. والنمطان (مبيعات/مشتريات)
// نموذجٌ واحد فيُختبَران معاً.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/theme/picpos_theme.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';
import 'package:picpos_erp/presentation/shared_widgets/credit_limit_indicator.dart';

import '../helpers/real_cairo_font.dart';

const _fieldKey = Key('picpos_party_search_field');
const _blockKey = Key('picpos_party_search_block');
const _phoneKey = Key('picpos_party_phone');

const _parties = [
  PicPosPartyOption(
    id: 5,
    name: 'شركة النيل',
    meta: '0791234567',
    creditLimit: 1000,
    balance: 200,
  ),
  PicPosPartyOption(id: 6, name: 'مؤسسة الفور'),
  PicPosPartyOption(id: 8, name: 'النيل للتجارة', meta: '0555000111'),
  PicPosPartyOption(id: 9, name: 'عميل نقدي', isCashParty: true),
];

Future<List<Map<String, dynamic>>> _pump(
  WidgetTester tester, {
  required PicPosInvoiceKind kind,
  Size size = const Size(1440, 900),
  double textScale = 1.0,
  TextDirection dir = TextDirection.rtl,
  List<PicPosPartyOption> parties = _parties,
  int? partyId,
  List<String>? overflows,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final saves = <Map<String, dynamic>>[];
  final previous = FlutterError.onError;
  final sink = overflows ?? <String>[];
  {
    FlutterError.onError = (d) {
      if (d.toString().contains('overflowed')) {
        final s = d.toString();
        final i = s.indexOf('creator:');
        sink.add(s.substring(0, s.indexOf('\n', s.indexOf('overflowed')) )  +
            (i < 0 ? '' : ' ' + s.substring(i, (i + 900).clamp(0, s.length))));
      }
    };
  }
  try {
    await tester.pumpWidget(MaterialApp(
      theme: PicPosTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: Directionality(textDirection: dir, child: child!),
      ),
      home: Scaffold(
        body: PicPosInvoiceForm(
          kind: kind,
          parties: parties,
          products: const [
            PicPosProductOption(
              id: 1,
              name: 'صنف تجريبي',
              salePrice: 100,
              costPrice: 60,
            ),
          ],
          warehouses: const [PicPosWarehouseOption(id: 2, name: 'المخزن')],
          costCenters: const [],
          systemTaxRate: 0,
          invoiceNumberPreview: 'INV-1',
          initialWarehouseId: 2,
          initial: partyId == null
              ? null
              : PicPosInvoiceInitial(
                  partyId: partyId, warehouseId: 2, lines: const []),
          onCancel: () {},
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
          }) async {
            saves.add({'partyId': partyId, 'net': net, 'paid': paid});
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  } finally {
    FlutterError.onError = previous;
  }
  // تجاوزاتُ بقيّة النموذج ليست من هذه الخانة؛ تجاوزُها هي يُسقِط كلَّ اختبار.
  expect(sink.where((s) => s.contains('PicPosParty')), isEmpty,
      reason: sink.join('\n'));
  return saves;
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.tap(find.byKey(_fieldKey));
  await tester.pumpAndSettle();
  await tester.enterText(find.byKey(_fieldKey), text);
  await tester.pumpAndSettle();
}

Future<void> _addLineAndSave(WidgetTester tester) async {
  await tester.enterText(find.byKey(quickAddSearchKey), 'صنف تجريبي');
  await tester.tap(find.text('إضافة'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('مراجعة واعتماد'));
  await tester.pump();
}

Finder _option(int id) => find.byKey(ValueKey('picpos_party_option_$id'));

void main() {
  setUpAll(loadRealCairoFont);

  for (final kind in PicPosInvoiceKind.values) {
    group('${kind.name}: خانةُ الطرف بحثٌ نصيٌّ', () {
      testWidgets('حقلٌ نصيٌّ بلا سهمِ قائمةٍ منسدلة', (tester) async {
        await _pump(tester, kind: kind);
        expect(find.byKey(_fieldKey), findsOneWidget);
        expect(
          find.descendant(
              of: find.byKey(_blockKey), matching: find.byType(TextField)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(_blockKey),
            matching: find.byIcon(PhosphorIconsBold.caretDown),
          ),
          findsNothing,
          reason: 'السهمُ يوحي بقائمةٍ منسدلة',
        );
        expect(find.byType(DropdownButton<int>), findsNothing);
        expect(find.byType(DropdownMenu<int>), findsNothing);
      });

      testWidgets('الكتابةُ تعرض المطابقاتِ بالاسم ولا تفتح حواراً',
          (tester) async {
        await _pump(tester, kind: kind);
        await _type(tester, 'النيل');
        expect(_option(5), findsOneWidget);
        expect(_option(8), findsOneWidget);
        expect(_option(6), findsNothing);
        expect(find.byType(Dialog), findsNothing,
            reason: 'البحثُ في الخانة نفسها لا في حوارٍ');
      });

      testWidgets('والبحثُ بالهاتف يجد الطرفَ', (tester) async {
        await _pump(tester, kind: kind);
        await _type(tester, '0791');
        expect(_option(5), findsOneWidget);
        expect(_option(6), findsNothing);
        expect(_option(8), findsNothing);
      });

      testWidgets('ما يبدأ بالنصّ يتقدّم على ما يحتويه', (tester) async {
        await _pump(tester, kind: kind);
        await _type(tester, 'النيل');
        final startsWith = tester.getTopLeft(_option(8)).dy;
        final contains = tester.getTopLeft(_option(5)).dy;
        expect(startsWith, lessThan(contains));
      });

      testWidgets('الاختيارُ يضبط partyId الذي يصل الحفظَ', (tester) async {
        final saves = await _pump(tester, kind: kind);
        await _type(tester, 'الفور');
        await tester.tap(_option(6));
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(_fieldKey)).controller!.text,
          'مؤسسة الفور',
        );
        await _addLineAndSave(tester);
        expect(saves, hasLength(1));
        expect(saves.single['partyId'], 6);
      });

      testWidgets('بقاءُ السلوك القائم: نقرُ «اختر» ثمّ الاسم يختار',
          (tester) async {
        final saves = await _pump(tester, kind: kind);
        await tester.tap(find.text('اختر ${kind.partyLabel}'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('شركة النيل'));
        await tester.pumpAndSettle();
        await _addLineAndSave(tester);
        expect(saves.single['partyId'], 5);
      });

      testWidgets('نصٌّ بلا اختيارٍ لا يغيّر الطرفَ ويُستردّ الاسمُ',
          (tester) async {
        await _pump(tester, kind: kind, partyId: 5);
        await _type(tester, 'xyz');
        expect(_option(5), findsNothing);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(_fieldKey)).controller!.text,
          'شركة النيل',
          reason: 'خروجٌ بلا اختيارٍ يعيد اسمَ الطرف المختار',
        );
      });

      testWidgets('الاقتراحاتُ تظهر مع خمسة آلاف طرفٍ وتُقصَّر',
          (tester) async {
        final many = [
          for (var i = 0; i < 5000; i++)
            PicPosPartyOption(id: 1000 + i, name: 'طرف $i', meta: '07$i'),
        ];
        await _pump(tester, kind: kind, parties: many);
        await _type(tester, 'طرف 4');
        expect(find.byKey(const ValueKey('picpos_party_option_1004')),
            findsOneWidget);
        final shown = find.byWidgetPredicate((w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('picpos_party_option_'));
        expect(shown.evaluate().length, lessThanOrEqualTo(20));
      });
    });

    group('${kind.name}: رقمُ الموبايل', () {
      for (final dir in TextDirection.values) {
        for (final scale in [1.0, 1.3]) {
          for (final size in const [Size(1440, 900), Size(560, 900)]) {
            testWidgets(
                'ظاهرٌ كاملاً ${dir.name} ×$scale عرض ${size.width.toInt()}',
                (tester) async {
              final overflows = <String>[];
              await _pump(
                tester,
                kind: kind,
                dir: dir,
                textScale: scale,
                size: size,
                partyId: 5,
                overflows: overflows,
              );
              final phone = find.byKey(_phoneKey);
              expect(phone, findsOneWidget);
              expect(find.descendant(of: phone, matching: find.text('0791234567')),
                  findsOneWidget);
              final text = tester.widget<Text>(
                  find.descendant(of: phone, matching: find.text('0791234567')));
              expect(text.style!.fontSize, greaterThanOrEqualTo(12),
                  reason: 'خطٌّ مقروء');
              expect(text.overflow, isNot(TextOverflow.ellipsis));
              final render = tester.renderObject<RenderParagraph>(
                  find.descendant(of: phone, matching: find.text('0791234567')));
              expect(render.didExceedMaxLines, isFalse);
              final block = tester.getRect(find.byKey(_blockKey));
              final r = tester.getRect(phone);
              expect(block.contains(r.topLeft) && block.contains(r.bottomRight),
                  isTrue,
                  reason: 'الهاتفُ داخل خانة الترويسة غيرَ مقصوص');
              // التجاوزاتُ الأخرى في النموذج (جدول/دفع) ليست من هذه الخانة.
              final mine = overflows.where((s) => s.contains('PicPosParty'));
              expect(mine, isEmpty, reason: overflows.join('\n'));
            });
          }
        }
      }

      testWidgets('بلا هاتفٍ ⇒ لا سطرَ', (tester) async {
        await _pump(tester, kind: kind, partyId: 6);
        expect(find.byKey(_phoneKey), findsNothing);
      });

      testWidgets('اختيارُ طرفٍ ذي هاتفٍ يُظهره', (tester) async {
        await _pump(tester, kind: kind);
        expect(find.byKey(_phoneKey), findsNothing);
        await _type(tester, 'تجارة');
        await tester.tap(_option(8));
        await tester.pumpAndSettle();
        expect(find.descendant(
            of: find.byKey(_phoneKey), matching: find.text('0555000111')),
            findsOneWidget);
      });
    });
  }

  group('منطقُ الائتمان لم يتغيّر', () {
    testWidgets('عميلٌ بحدٍّ ⇒ المؤشّرُ، والنقديُّ ⇒ بلا مؤشّر', (tester) async {
      await _pump(tester, kind: PicPosInvoiceKind.sales, partyId: 5);
      expect(find.byType(CreditLimitIndicator), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, kind: PicPosInvoiceKind.sales, partyId: 9);
      expect(find.byType(CreditLimitIndicator), findsNothing);
    });
  });

  group('معاينةُ A4 تستلم الهاتف', () {
    test('العقدُ والمنادي والمولِّدُ يمرّرون customerPhone', () {
      final svc =
          File('lib/services/printing_service.dart').readAsStringSync();
      final sig = svc.indexOf('Future<bool> previewSalesInvoiceA4({');
      expect(sig, isNonNegative);
      expect(svc.substring(sig, sig + 400), contains('String? customerPhone'));
      final dialogs = File(
              'lib/presentation/sales_invoices_picpos/screens/sales_invoice_dialogs.dart')
          .readAsStringSync();
      final call = dialogs.indexOf('.previewSalesInvoiceA4(');
      expect(call, isNonNegative);
      expect(dialogs.substring(call, call + 900), contains('customerPhone:'));
      final gen = File('lib/services/invoice_generator.dart').readAsStringSync();
      final g = gen.indexOf('static Future<bool> printSalesInvoice({');
      expect(gen.substring(g, g + 2500), contains('String? customerPhone'));
    });
  });
}
