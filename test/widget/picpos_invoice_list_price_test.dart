// سعر قائمة القناة على سطور فاتورة A4 للمبيعات: عند الإضافة، ومع الكمية، ومع
// المخزن، وسعر كتبه المستخدم يبقى.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

void main() {
  const items = [
    PicPosProductOption(
        id: 1, name: 'شاورما', salePrice: 2.5, costPrice: 1, barcode: '111111'),
    PicPosProductOption(
        id: 2, name: 'بطاطا', salePrice: 1, costPrice: 0.5, barcode: '222222'),
  ];

  /// قائمة فرع المخزن 2 وحده: 2.800، ومن 3 حبات 2.200.
  ({double price, int priceListId})? branchList(int productId,
          {required double quantity, required int? warehouseId}) =>
      productId == 1 && warehouseId == 2
          ? (price: quantity >= 3 ? 2.2 : 2.8, priceListId: 9)
          : null;

  Future<List<Map<String, dynamic>>> pump(WidgetTester tester,
      {PicPosListPriceOf? listPriceOf}) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final saved = <Map<String, dynamic>>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: PicPosInvoiceForm(
          kind: PicPosInvoiceKind.sales,
          parties: const [PicPosPartyOption(id: 5, name: 'شركة النيل')],
          products: items,
          warehouses: const [
            PicPosWarehouseOption(id: 2, name: 'مخزن الفرع', branchName: 'ف'),
            PicPosWarehouseOption(id: 3, name: 'مخزن آخر', branchName: 'غ'),
          ],
          costCenters: const [],
          systemTaxRate: 0,
          invoiceNumberPreview: 'INV-1',
          initialWarehouseId: 2,
          listPriceOf: listPriceOf,
          onCancel: () {},
          onSaveDraft: ({
            required partyId,
            required notes,
            required items,
            required subtotal,
            required discount,
            required tax,
            required net,
          }) async =>
              saved
                ..clear()
                ..addAll(items),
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
          }) async {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return saved;
  }

  Future<void> add(WidgetTester tester, String name) async {
    await tester.enterText(find.byKey(quickAddSearchKey), name);
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String value) async {
    final field = find.descendant(
        of: find.byKey(ValueKey(key)), matching: find.byType(EditableText));
    await tester.enterText(
        field.evaluate().isEmpty ? find.byKey(ValueKey(key)) : field, value);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  /// (السعر، القائمة) كما يصلان الحفظ.
  Future<List<(Object?, Object?)>> lines(
      WidgetTester tester, List<Map<String, dynamic>> saved) async {
    await tester.tap(find.byKey(const Key('picpos_invoice_save_draft')));
    await tester.pumpAndSettle();
    return [for (final l in saved) (l['unitPrice'], l['priceListId'])];
  }

  testWidgets('الإضافة بسعر القائمة، والكمية 3 بشريحتها، وغير المسعَّر بالبطاقة',
      (tester) async {
    final saved = await pump(tester, listPriceOf: branchList);
    await add(tester, 'شاورما');
    await add(tester, 'بطاطا');
    expect(await lines(tester, saved), [(2.8, 9), (1.0, null)]);
    await type(tester, 'qty_1', '3');
    expect(await lines(tester, saved), [(2.2, 9), (1.0, null)]);
    await type(tester, 'qty_1', '2');
    expect(await lines(tester, saved), [(2.8, 9), (1.0, null)]);
  });

  testWidgets('سعر كتبه المستخدم يبقى مع الكمية وبلا رقم قائمة', (tester) async {
    final saved = await pump(tester, listPriceOf: branchList);
    await add(tester, 'شاورما');
    await type(tester, 'price_1', '2.5');
    await type(tester, 'qty_1', '3');
    expect(await lines(tester, saved), [(2.5, null)]);
  });

  testWidgets('تغيير المخزن إلى فرع بلا قائمة يعيد سعر البطاقة', (tester) async {
    final saved = await pump(tester, listPriceOf: branchList);
    await add(tester, 'شاورما');
    await tester.tap(find.text('مخزن الفرع'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مخزن آخر').last);
    await tester.pumpAndSettle();
    expect(await lines(tester, saved), [(2.5, null)]);
  });

  testWidgets('بلا قوائم: سعر البطاقة كما كان', (tester) async {
    final saved = await pump(tester);
    await add(tester, 'شاورما');
    await type(tester, 'qty_1', '3');
    expect(await lines(tester, saved), [(2.5, null)]);
  });
}
