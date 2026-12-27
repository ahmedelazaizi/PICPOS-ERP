// SELL-1 — حقلُ «موظف البيع» في نموذج فاتورة المبيعات A4.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

const _field = Key('picpos_sales_employee_field');
const _employees = [
  PicPosNamedOption(id: 71, name: 'سلمى'),
  PicPosNamedOption(id: 72, name: 'وائل'),
];

Future<List<String>> _pump(
  WidgetTester tester, {
  PicPosInvoiceKind kind = PicPosInvoiceKind.sales,
  List<PicPosNamedOption> employees = _employees,
}) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final calls = <String>[];
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: Scaffold(
      body: PicPosInvoiceForm(
        kind: kind,
        parties: const [PicPosPartyOption(id: 5, name: 'شركة النيل', meta: '')],
        products: const [
          PicPosProductOption(
              id: 1, name: 'صنف', salePrice: 100, costPrice: 60, taxRate: 0),
        ],
        warehouses: const [PicPosWarehouseOption(id: 2, name: 'الرئيسي')],
        costCenters: const [],
        systemTaxRate: 0,
        invoiceNumberPreview: 'INV-1',
        userName: 'محمود',
        salesEmployees: employees,
        onSalesEmployeeChanged: (e) => calls.add('employee:${e?.id}'),
        initial: const PicPosInvoiceInitial(
          lines: [
            PicPosInvoiceLine(
              productId: 1,
              productName: 'صنف',
              quantity: 1,
              unitPrice: 100,
              taxRate: 0,
              taxEnabled: false,
            ),
          ],
          partyId: 5,
          warehouseId: 2,
          paid: 100,
        ),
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
        }) async =>
            calls.add('save'),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return calls;
}

Future<void> _choose(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(_field));
  await tester.pumpAndSettle();
  await tester.tap(find.text(name).last);
  await tester.pumpAndSettle();
}

Future<void> _approve(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('picpos_invoice_approve')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('المختارُ يُسلَّم قبل الحفظ، و«البائع» يبقى المستخدمَ الداخل',
      (tester) async {
    final calls = await _pump(tester);
    await _choose(tester, 'وائل');
    expect(
        find.descendant(of: find.byKey(_field), matching: find.text('وائل')),
        findsOneWidget);
    expect(find.text('محمود'), findsOneWidget);
    await _approve(tester);
    expect(calls, ['employee:72', 'save']);
  });

  testWidgets('اختياريّ: الحفظُ بلا اختيارٍ يمرّ ويُسلَّم فارغاً',
      (tester) async {
    final calls = await _pump(tester);
    await _approve(tester);
    expect(calls, ['employee:null', 'save']);
  });

  testWidgets('«بلا» يلغي الاختيار', (tester) async {
    final calls = await _pump(tester);
    await _choose(tester, 'سلمى');
    await _choose(tester, 'بلا');
    await _approve(tester);
    expect(calls, ['employee:null', 'save']);
  });

  testWidgets('لا حقلَ في المشتريات ولا بلا موظفين', (tester) async {
    await _pump(tester, kind: PicPosInvoiceKind.purchase);
    expect(find.byKey(_field), findsNothing);
    await _pump(tester, employees: const []);
    expect(find.byKey(_field), findsNothing);
  });
}
