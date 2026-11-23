// عرض السعر B2–B4: التحقق تحت الحقل وملخّص كل الأسباب، «صالح حتى» (firstDate
// وتنبيه فوري)، حالةُ الضريبة النصية، مندوب ومرجع العميل، المستندات الناتجة
// القابلة للفتح، الحالات والصلاحيات والإلغاء، النقر المزدوج، قفل المخزن، F9.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quotation_draft.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/presentation/quotations_picpos/quotation_form_picpos.dart';

import '../helpers/sales_doc_fakes.dart';
import '../helpers/sales_doc_form_harness.dart';

final _today = DateTime(2026, 11, 16);

QuotationDraft _draft({
  List<SalesDocumentLine>? lines,
  int? customer = 8,
  int? id,
  String status = QuotationStatus.draft,
  DateTime? validity,
  bool snapshot = false,
  int? toOrder,
  String? orderNumber,
  int? toInvoice,
  String? reason,
}) =>
    QuotationDraft(
      id: id,
      quotationNumber: id == null ? null : 'QUOT-0001586',
      quotationDate: DateTime(2026, 11, 15),
      validityDate: validity ?? DateTime(2026, 11, 30),
      pricesIncludeTax: snapshot,
      customerId: customer,
      warehouseId: 2,
      currencyId: 1,
      status: status,
      convertedToSalesOrderId: toOrder,
      convertedToSalesOrderNumber: orderNumber,
      convertedToInvoiceId: toInvoice,
      cancelReason: reason,
      lines: lines ?? sampleDocLines(),
    );

Widget _form(
  FakeQuoteRepo repo,
  QuotationDraft d, {
  bool systemInclusive = false,
  bool canApprove = true,
  bool canConvert = true,
  bool canCancel = true,
  bool canEdit = true,
  ValueChanged<int>? onOrder,
  ValueChanged<int>? onOpenOrder,
}) =>
    QuotationFormPicpos(
      repository: repo,
      lookups: docLookups(inclusive: systemInclusive),
      initial: d,
      systemTaxRate: 16,
      clock: () => _today,
      canApprove: canApprove,
      canConvert: canConvert,
      canCancel: canCancel,
      canEdit: canEdit,
      onSalesOrderCreated: onOrder,
      onOpenSalesOrder: onOpenOrder,
    );

Finder _in(String key, Finder what) =>
    find.descendant(of: find.byKey(Key(key)), matching: what);

bool _enabled(WidgetTester t, String key) {
  final b = find.descendant(
      of: find.byKey(Key(key)),
      matching: find.byWidgetPredicate(
          (w) => w is FilledButton || w is OutlinedButton));
  final w = t.widget(b.first);
  return (w is FilledButton ? w.onPressed : (w as OutlinedButton).onPressed) !=
      null;
}

void main() {
  setUpAll(loadDocFonts);

  group('B2 التحقق', () {
    testWidgets('بلا عميل ولا صنف: نصّان تحت الحقلين والزر معطَّل والملخّص بالسببين',
        (tester) async {
      await pumpDocForm(tester,
          _form(FakeQuoteRepo(), _draft(lines: const [], customer: null)));
      expect(_in('picpos_doc_note_customer', find.text('اختر العميل.')),
          findsOneWidget);
      expect(_in('picpos_doc_note_lines', find.text('أضف صنفاً واحداً على الأقل.')),
          findsOneWidget);
      expect(_enabled(tester, 'q_save_approve'), isFalse);
      final summary = find.byKey(const Key('picpos_doc_blockers'));
      expect(find.descendant(of: summary, matching: find.text('اختر العميل.')),
          findsOneWidget);
      expect(
          find.descendant(
              of: summary, matching: find.text('أضف صنفاً واحداً على الأقل.')),
          findsOneWidget);
      expect(find.text('العميل *'), findsOneWidget);
    });

    testWidgets('صالح حتى < تاريخ العرض ⇒ رسالة تحت الحقل والاعتماد معطَّل',
        (tester) async {
      await pumpDocForm(
          tester, _form(FakeQuoteRepo(), _draft(validity: DateTime(2026, 11, 1))));
      expect(
          _in('picpos_doc_note_validity',
              find.text('تاريخ الصلاحية قبل تاريخ العرض.')),
          findsOneWidget);
      expect(_enabled(tester, 'q_save_approve'), isFalse);
    });

    testWidgets('منتقي «صالح حتى»: أول تاريخ = تاريخ العرض', (tester) async {
      await pumpDocForm(tester, _form(FakeQuoteRepo(), _draft()));
      await tester.ensureVisible(find.byKey(const Key('q_validity')));
      await tester.tap(find.byKey(const Key('q_validity')));
      await tester.pumpAndSettle();
      final cal = tester.widget<CalendarDatePicker>(find.byType(CalendarDatePicker));
      expect(cal.firstDate, DateTime(2026, 11, 15));
    });

    testWidgets('منتقي بتاريخٍ قديم لا ينهار (initialDate يُضبط)', (tester) async {
      await pumpDocForm(
          tester, _form(FakeQuoteRepo(), _draft(validity: DateTime(2026, 11, 1))));
      await tester.tap(find.byKey(const Key('q_validity')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(CalendarDatePicker), findsOneWidget);
    });

    testWidgets('حالة الضريبة نصاً: غير شاملة / شاملة، والمربع مقفل', (tester) async {
      await pumpDocForm(tester, _form(FakeQuoteRepo(), _draft()));
      expect(tester.widget<Text>(find.byKey(const Key('q_tax_status'))).data,
          'الأسعار غير شاملة للضريبة (16%) — من إعداد النظام');
      await pumpDocForm(
          tester, _form(FakeQuoteRepo(), _draft(), systemInclusive: true));
      expect(tester.widget<Text>(find.byKey(const Key('q_tax_status'))).data,
          'الأسعار شاملة للضريبة (16%) — من إعداد النظام');
      expect(
          tester
              .widget<CheckboxListTile>(find.byKey(const Key('q_prices_include_tax')))
              .onChanged,
          isNull);
    });

    testWidgets('المندوب ومرجع العميل يُحفظان في المسودة', (tester) async {
      final repo = FakeQuoteRepo();
      await pumpDocForm(tester, _form(repo, _draft()));
      await tester.enterText(find.byKey(const Key('q_customer_ref')), 'PO-9');
      await tester.ensureVisible(find.byKey(const Key('q_rep')));
      await tester.tap(find.byKey(const Key('q_rep')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('أحمد العلي').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('q_save_draft')));
      await tester.pumpAndSettle();
      expect(repo.saves.single.customerRef, 'PO-9');
      expect(repo.saves.single.repEmployeeId, 4);
    });
  });

  group('B3 التدفق والحالات', () {
    testWidgets('محوَّل: رقم الطلب ظاهر وقابل للنقر وزر التحويل مخفي', (tester) async {
      int? opened;
      await pumpDocForm(
        tester,
        _form(FakeQuoteRepo(),
            _draft(
                id: 5,
                status: QuotationStatus.convertedToOrder,
                toOrder: 77,
                orderNumber: 'SO-00077'),
            onOpenOrder: (i) => opened = i),
      );
      expect(_in('q_linked_order', find.text('SO-00077')), findsOneWidget);
      await tester.tap(find.byKey(const Key('q_linked_order')));
      expect(opened, 77);
      expect(find.byKey(const Key('q_to_order')), findsNothing);
      expect(find.byKey(const Key('q_approve_convert')), findsNothing);
    });

    testWidgets('بعد التحويل يُقرأ رقم الطلب من المنفذ ويظهر', (tester) async {
      await pumpDocForm(
          tester,
          _form(FakeQuoteRepo(),
              _draft(id: 5, status: QuotationStatus.approved)));
      await tester.tap(find.byKey(const Key('q_to_order')));
      await tester.pumpAndSettle();
      expect(_in('q_linked_order', find.text('SO-000077')), findsOneWidget);
    });

    testWidgets('مسودة: لا تحويل مباشر، وبلا صلاحية الأزرار غير موجودة',
        (tester) async {
      await pumpDocForm(
          tester,
          _form(FakeQuoteRepo(), _draft(id: 5),
              canApprove: false, canCancel: false));
      expect(find.byKey(const Key('q_to_order')), findsNothing);
      expect(find.byKey(const Key('q_save_approve')), findsNothing);
      expect(find.byKey(const Key('q_approve_convert')), findsNothing);
      expect(find.byKey(const Key('q_cancel')), findsNothing);
      expect(find.byKey(const Key('q_save_draft')), findsOneWidget);

      await pumpDocForm(
          tester,
          _form(FakeQuoteRepo(),
              _draft(id: 5, status: QuotationStatus.approved),
              canConvert: false));
      expect(find.byKey(const Key('q_to_order')), findsNothing);
      expect(find.byKey(const Key('q_to_invoice')), findsNothing);

      await pumpDocForm(tester,
          _form(FakeQuoteRepo(), _draft(id: 5), canEdit: false));
      expect(find.byKey(const Key('q_save_draft')), findsNothing);
      expect(find.byKey(const Key('q_save_approve')), findsNothing);
    });

    testWidgets('ملغى: قراءة فقط مع السبب', (tester) async {
      await pumpDocForm(
        tester,
        _form(FakeQuoteRepo(),
            _draft(id: 5, status: QuotationStatus.cancelled, reason: 'انتهى الاتفاق')),
      );
      expect(_in('q_cancel_banner', find.textContaining('انتهى الاتفاق')),
          findsOneWidget);
      expect(_in('q_status_chip', find.text('ملغى')), findsOneWidget);
      expect(find.byKey(picposDocSearchKeyForTest), findsNothing);
      for (final k in ['q_save_approve', 'q_save_draft', 'q_cancel', 'q_to_order', 'q_to_invoice']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
    });

    testWidgets('الإلغاء بسبب يمرَّر للمنفذ', (tester) async {
      final repo = FakeQuoteRepo();
      await pumpDocForm(tester, _form(repo, _draft(id: 5)));
      await tester.tap(find.byKey(const Key('q_cancel')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const Key('picpos_doc_cancel_reason')), 'سعر أفضل');
      await tester.pump();
      await tester.tap(find.byKey(const Key('picpos_doc_cancel_confirm')));
      await tester.pumpAndSettle();
      expect(repo.cancels, [(id: 5, reason: 'سعر أفضل')]);
      expect(_in('q_status_chip', find.text('ملغى')), findsOneWidget);
      expect(_in('q_cancel_banner', find.textContaining('سعر أفضل')), findsOneWidget);
    });

    testWidgets('النقر المزدوج على «تحويل» ⇒ نداءٌ واحد', (tester) async {
      final repo = FakeQuoteRepo()..convertGate = Completer<void>();
      await pumpDocForm(tester,
          _form(repo, _draft(id: 5, status: QuotationStatus.approved)));
      await tester.tap(find.byKey(const Key('q_to_order')));
      await tester.tap(find.byKey(const Key('q_to_order')), warnIfMissed: false);
      await tester.pump();
      repo.convertGate!.complete();
      await tester.pumpAndSettle();
      expect(repo.toOrder, [5]);
    });
  });

  group('B4 الإدخال', () {
    testWidgets('المخزن مقفل بعد سطر مع «تغيير المخزن»', (tester) async {
      await pumpDocForm(tester, _form(FakeQuoteRepo(), _draft()));
      expect(
          tester
              .widget<DropdownButton<int>>(
                  _in('q_warehouse', find.byType(DropdownButton<int>)))
              .onChanged,
          isNull);
      await tester.ensureVisible(find.byKey(const Key('q_change_warehouse')));
      await tester.tap(find.byKey(const Key('q_change_warehouse')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picpos_doc_confirm_yes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_doc_row_0')), findsNothing);
    });

    testWidgets('F9 يحفظ ويعتمد', (tester) async {
      final repo = FakeQuoteRepo();
      await pumpDocForm(tester, _form(repo, _draft()));
      await tester.showKeyboard(find.byKey(const Key('q_customer_ref')));
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pumpAndSettle();
      expect(repo.approvals, hasLength(1));
    });

    testWidgets('كمية كسرية 1.4 × 12.345 في العرض', (tester) async {
      await pumpDocForm(
          tester,
          _form(
              FakeQuoteRepo(),
              _draft(lines: const [
                SalesDocumentLine(
                    productId: 1,
                    productName: 'قماش',
                    quantity: 1.4,
                    unitPrice: 12.345,
                    unitName: 'متر'),
              ])));
      expect(_in('picpos_doc_row_0', find.text('17.283')), findsOneWidget);
    });
  });

  group('لقطات', () {
    testWidgets('عرض السعر: حالات ومقاسات', (tester) async {
      Future<void> snap(String name, Widget form,
          {double w = 1366,
          double scale = 1.0,
          double h = 1000,
          TextDirection dir = TextDirection.rtl}) async {
        final s = await pumpDocForm(tester, form,
            width: w, height: h, textScale: scale, direction: dir);
        await snapDoc(tester, s, 'quotation', name);
      }

      final repo = FakeQuoteRepo();
      await snap('b_empty_1366',
          _form(repo, _draft(lines: const [], customer: null)));
      await snap('b_lines_1366', _form(repo, _draft(id: 5), systemInclusive: true));
      await snap('b_lines_1024', _form(repo, _draft(id: 5)), w: 1024);
      await snap('b_lines_824', _form(repo, _draft(id: 5)), w: 824, h: 1500);
      await snap('b_lines_1366_x1.25', _form(repo, _draft(id: 5)), scale: 1.25, h: 1150);
      await snap('b_lines_1366_x1.5', _form(repo, _draft(id: 5)), scale: 1.5, h: 1800);
      await snap('b_lines_824_x1.5', _form(repo, _draft(id: 5)), w: 824, scale: 1.5, h: 2600);
      await snap('b_lines_1366_ltr', _form(repo, _draft(id: 5)), dir: TextDirection.ltr);
      await snap('b_approved_1366',
          _form(repo, _draft(id: 5, status: QuotationStatus.approved)));
      await snap(
          'b_converted_1366',
          _form(
              repo,
              _draft(
                  id: 5,
                  status: QuotationStatus.convertedToOrder,
                  toOrder: 77,
                  orderNumber: 'SO-00077')));
      await snap(
          'b_cancelled_1366',
          _form(repo,
              _draft(id: 5, status: QuotationStatus.cancelled, reason: 'انتهى الاتفاق')));
      await snap('b_bad_validity_1366',
          _form(repo, _draft(id: 5, validity: DateTime(2026, 11, 1))));
    });
  });
}

/// مفتاحُ حقل البحث المشترك (للتأكّد من غيابه في القراءة فقط).
const picposDocSearchKeyForTest = Key('picpos_doc_search');
