// B1 (تنسيق الأرقام والخصم) لواجهتَي طلب البيع وعرض السعر: فاصل الآلاف،
// «إجمالي الخصم» و«الإجمالي شامل الضريبة» و«الخصم %»، سطر السكر 330.600 في
// **العرض أيضاً**، ورفضُ خصم المبلغ الأكبر من السطر **برسالة**.
//
// كُتب قبل الكود وفشل (فاصل الآلاف غائب، والرفض صامت)؛ القيمُ المتوقَّعة
// محسوبةٌ يدوياً: 500 + 285 + 1065 = 1850 صافياً… انظر sales_order_quotation_draft_test.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quotation_draft.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';
import 'package:picpos_erp/presentation/quotations_picpos/quotation_form_picpos.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/picpos_doc_widgets.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/sales_order_form_picpos.dart';

import '../helpers/sales_doc_fakes.dart';
import '../helpers/sales_doc_form_harness.dart';


Widget _order({List<SalesDocumentLine>? lines}) => SalesOrderFormPicpos(
      repository: FakeOrderRepo(),
      lookups: kDocLookups,
      initial: SalesOrderDraft(
        orderDate: DateTime(2026, 11, 15),
        customerId: 7,
        warehouseId: 2,
        currencyId: 1,
        lines: lines ?? sampleDocLines(),
      ),
    );

Widget _quote({List<SalesDocumentLine>? lines}) => QuotationFormPicpos(
      repository: FakeQuoteRepo(),
      lookups: kDocLookups,
      systemTaxRate: 16,
      clock: () => DateTime(2026, 11, 16),
      initial: QuotationDraft(
        id: 5,
        quotationNumber: 'QUOT-0001586',
        quotationDate: DateTime(2026, 11, 15),
        validityDate: DateTime(2026, 11, 30),
        pricesIncludeTax: false,
        customerId: 8,
        warehouseId: 2,
        currencyId: 1,
        lines: lines ?? sampleDocLines(),
      ),
    );

Finder _in(String key, Finder what) =>
    find.descendant(of: find.byKey(Key(key)), matching: what);

void main() {
  setUpAll(loadDocFonts);

  test('picposDocMoney: فاصل الآلاف وثلاث خانات', () {
    expect(picposDocMoney(1235.4), '1,235.400');
    expect(picposDocMoney(330.6), '330.600');
    expect(picposDocMoney(2146), '2,146.000');
    expect(picposDocMoney(1234567.891), '1,234,567.891');
    expect(picposDocMoney(0), '0.000');
    expect(picposDocMoney(-1500.5), '-1,500.500');
  });

  for (final isOrder in [true, false]) {
    final name = isOrder ? 'طلب البيع' : 'عرض السعر';
    group(name, () {
      Widget form({List<SalesDocumentLine>? lines}) =>
          isOrder ? _order(lines: lines) : _quote(lines: lines);

      testWidgets('سطر السكر 330.600 والمجاميع منسَّقة', (tester) async {
        await pumpDocForm(tester, form());
        expect(_in('picpos_doc_row_1', find.text('330.600')), findsOneWidget);
        expect(_in('picpos_doc_row_2', find.text('1,235.400')), findsOneWidget);
        expect(_in('picpos_doc_subtotal', find.text('1,865.000')),
            findsOneWidget);
        expect(_in('picpos_doc_discount', find.text('- 15.000')),
            findsOneWidget);
        expect(_in('picpos_doc_tax', find.text('296.000')), findsOneWidget);
        expect(_in('picpos_doc_grand', find.textContaining('2,146.000')),
            findsOneWidget);
      });

      testWidgets('العناوين: الخصم % وإجمالي الخصم والإجمالي شامل الضريبة',
          (tester) async {
        await pumpDocForm(tester, form());
        final card = find.byKey(const Key('picpos_doc_lines_card'));
        expect(find.descendant(of: card, matching: find.text('الخصم %')),
            findsOneWidget);
        expect(
            find.descendant(
                of: card, matching: find.text('الإجمالي شامل الضريبة')),
            findsOneWidget);
        expect(_in('picpos_doc_discount', find.text('إجمالي الخصم')),
            findsOneWidget);
      });

      testWidgets('كميات كسرية 1.4 × سعر بثلاث خانات', (tester) async {
        const one = [
          SalesDocumentLine(
            productId: 1,
            productName: 'قماش',
            quantity: 1.4,
            unitPrice: 12.345,
            unitName: 'متر',
          ),
        ];
        await pumpDocForm(tester, form(lines: one));
        // 1.4 × 12.345 = 17.283
        expect(_in('picpos_doc_row_0', find.text('17.283')), findsOneWidget);
        expect(_in('picpos_doc_subtotal', find.text('17.283')), findsOneWidget);
      });

      testWidgets('خصم مبلغ أكبر من السطر ⇒ رفضٌ برسالة ولا يتغيّر الحساب',
          (tester) async {
        await pumpDocForm(tester, form());
        // السطر الثاني 300؛ نحوّل الخلية إلى «مبلغ» ثم نكتب 400.
        final tog1 = find.descendant(
            of: find.byKey(const Key('picpos_doc_row_1')),
            matching: find.byKey(const Key('picpos_doc_disc_toggle')));
        await tester.ensureVisible(tog1);
        await tester.pump();
        await tester.tap(tog1);
        await tester.pump();
        await tester.enterText(
            _in('picpos_doc_disc_1', find.byType(TextField)), '400');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(find.text('مبلغ الخصم أكبر من قيمة السطر.'), findsOneWidget);
        expect(_in('picpos_doc_discount', find.text('- 15.000')),
            findsOneWidget);
      });

      testWidgets('خصم مبلغ 15.000 على سطر 300 ⇒ 5% والنتيجة نفسها',
          (tester) async {
        const line = [
          SalesDocumentLine(
            productId: 2,
            productName: 'سكر',
            quantity: 30,
            unitPrice: 10,
            taxRate: 16,
          ),
        ];
        await pumpDocForm(tester, form(lines: line));
        final tog0 = find.descendant(
            of: find.byKey(const Key('picpos_doc_row_0')),
            matching: find.byKey(const Key('picpos_doc_disc_toggle')));
        await tester.ensureVisible(tog0);
        await tester.pump();
        await tester.tap(tog0);
        await tester.pump();
        await tester.enterText(
            _in('picpos_doc_disc_0', find.byType(TextField)), '15');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(_in('picpos_doc_row_0', find.text('330.600')), findsOneWidget);
        expect(_in('picpos_doc_discount', find.text('- 15.000')),
            findsOneWidget);
      });
    });
  }
}
