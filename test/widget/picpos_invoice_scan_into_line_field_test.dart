// مسحُ باركود والتركيزُ في حقلٍ رقميٍّ من سطر الفاتورة (PUR-1/PUR-3)، وتصحيحُ
// خصمٍ محصور (PUR-2).
//
// القارئُ يكتب **حيث المؤشّر** لا في آخر النصّ. فالمقيسُ أنّ الحقلَ يعود إلى
// ما كان قبل أوّل حرفٍ من الدفعة، وأنّ ما لم يكتبه المستخدمُ لا يُثبَّت.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

const _exact = 12.3456789;
const _scanned = '6221234567890';

typedef _Save = ({List<Map<String, dynamic>> items, double net});

Future<List<_Save>> _pump(
  WidgetTester tester, {
  PicPosInvoiceKind kind = PicPosInvoiceKind.purchase,
  double price = _exact,
}) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final saves = <_Save>[];
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: Scaffold(
      body: PicPosInvoiceForm(
        kind: kind,
        purchaseCostEditable: true,
        parties: const [PicPosPartyOption(id: 5, name: 'طرف', meta: '')],
        products: const [
          PicPosProductOption(
              id: 1,
              name: 'أ',
              salePrice: 60,
              costPrice: 60,
              barcode: '6001'),
          PicPosProductOption(
              id: 2,
              name: 'ب',
              salePrice: 7,
              costPrice: 7,
              barcode: _scanned),
        ],
        warehouses: const [PicPosWarehouseOption(id: 1, name: 'المخزن')],
        costCenters: const [],
        systemTaxRate: 0,
        invoiceNumberPreview: 'PUR-1',
        onCancel: () {},
        initial: PicPosInvoiceInitial(
          partyId: 5,
          warehouseId: 1,
          paymentMethod: 'credit',
          lines: [
            PicPosInvoiceLine(
                productId: 1,
                productName: 'أ',
                quantity: 1,
                unitPrice: price),
          ],
        ),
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
            saves.add((items: items, net: net)),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return saves;
}

EditableText _focused(WidgetTester tester) => tester.widget<EditableText>(
    find.byWidgetPredicate((w) => w is EditableText && w.focusNode.hasFocus));

/// يركّز الحقلَ ويضع المؤشّرَ عند [caret] من نصّه (`null` = آخره).
Future<void> _focusAt(WidgetTester tester, Key key, int? caret) async {
  await tester.tap(find.byKey(key));
  await tester.pump();
  final text = _focused(tester).controller.text;
  tester.testTextInput.updateEditingValue(TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: caret ?? text.length),
  ));
  await tester.pump();
}

/// ماسحٌ (keyboard wedge): حدثُ مفتاحٍ ثمّ إدخالُ الحرف **عند المؤشّر**.
Future<void> _scan(WidgetTester tester, String code) async {
  var value = _focused(tester).controller.value;
  for (final ch in code.split('')) {
    final key = LogicalKeyboardKey(ch.codeUnitAt(0));
    await tester.sendKeyDownEvent(key, character: ch);
    final at = value.selection;
    value = TextEditingValue(
      text: value.text.replaceRange(at.start, at.end, ch),
      selection: TextSelection.collapsed(offset: at.start + 1),
    );
    tester.testTextInput.updateEditingValue(value);
    await tester.sendKeyUpEvent(key);
  }
  await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _type(WidgetTester tester, Key key, String text) async {
  await tester.enterText(find.byKey(key), text);
  await tester.pump();
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('picpos_invoice_approve')));
  await tester.pumpAndSettle();
}

void main() {
  const price = ValueKey('price_1');
  const qty = ValueKey('qty_1');
  const discount = ValueKey('discount_1');
  const carets = {'أوّله': 0, 'وسطه': 3, 'آخره': null};

  group('PUR-1 — مسحٌ والمؤشّرُ في حقلٍ لم يُكتب فيه', () {
    for (final caret in carets.entries) {
      testWidgets('سعرُ الشراء، المؤشّرُ في ${caret.key}', (tester) async {
        final saves = await _pump(tester);
        await _focusAt(tester, price, caret.value);
        await _scan(tester, _scanned);
        await _save(tester);
        expect(saves.single.items, hasLength(2), reason: 'الصنفُ الممسوح');
        expect(saves.single.items.first['unitCost'], _exact);
      });

      testWidgets('سعرُ البيع، المؤشّرُ في ${caret.key}', (tester) async {
        final saves = await _pump(tester, kind: PicPosInvoiceKind.sales);
        await _focusAt(tester, price, caret.value);
        await _scan(tester, _scanned);
        await _save(tester);
        expect(saves.single.items.first['unitPrice'], _exact);
      });

      testWidgets('الخصم، المؤشّرُ في ${caret.key}', (tester) async {
        final saves = await _pump(tester, price: 60);
        await _focusAt(tester, discount, caret.value);
        await _scan(tester, _scanned);
        await _save(tester);
        expect(saves.single.items, hasLength(2));
        expect(saves.single.items.first['discount'], 0);
      });

      testWidgets('الكمّيّة، المؤشّرُ في ${caret.key}', (tester) async {
        final saves = await _pump(tester);
        await _focusAt(tester, qty, caret.value?.clamp(0, 1));
        await _scan(tester, _scanned);
        await _save(tester);
        expect(saves.single.items.first['quantity'], 1);
      });
    }

    testWidgets('وما كتبه المستخدمُ قبل المسح يبقى ويُثبَّت', (tester) async {
      final saves = await _pump(tester);
      await _type(tester, price, '15');
      await _scan(tester, _scanned);
      await _save(tester);
      expect(saves.single.items.first['unitCost'], 15);
    });
  });

  group('PUR-3', () {
    testWidgets('كمّيّةٌ مكتوبةٌ ثمّ مسحُ الصنف نفسِه ⇒ تُزاد عليها',
        (tester) async {
      final saves = await _pump(tester);
      await _type(tester, qty, '50');
      await _scan(tester, '6001');
      await _save(tester);
      expect(saves.single.items.single['quantity'], 51);
    });

    testWidgets('نقرةُ الضريبة لا تمحو السعرَ المكتوب', (tester) async {
      final saves = await _pump(tester);
      await _type(tester, price, '75');
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('picpos_line_row_1')),
          matching: find.byIcon(PhosphorIconsBold.prohibit)));
      await tester.pumpAndSettle();
      await _save(tester);
      expect(saves.single.items.single['unitCost'], 75);
    });
  });

  group('PUR-2 — تصحيحُ خصمٍ محصور', () {
    testWidgets('100 على 60 ثمّ 60، فالكمّيّةُ 2 لا تعيد المئة', (tester) async {
      final saves = await _pump(tester, price: 60);
      await _type(tester, discount, '100');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await _type(tester, discount, '60');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await _type(tester, qty, '2');
      await _save(tester);
      expect(saves.single.items.single['discount'], 60);
      expect(saves.single.net, 60);
    });
  });
}
