// طلب البيع B2–B4: التحقق تحت الحقل وملخّص كل الأسباب وطريقة الدفع شرطُ
// اعتماد، المصدر وشريط التدفق، الحالات والصلاحيات والإلغاء، النقر المزدوج،
// قفل المخزن، F2/F9 والتركيز وEnter، و100 سطر، و824×1.5.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/picpos_doc_lines_card.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/sales_order_form_picpos.dart';

import '../helpers/sales_doc_fakes.dart';
import '../helpers/sales_doc_form_harness.dart';

SalesOrderDraft _draft({
  List<SalesDocumentLine>? lines,
  int? customer = 7,
  int? warehouse = 2,
  String? payment = 'cash',
  int? quotation,
  String? quotationNumber,
  String status = 'draft',
  int? id,
  int? invoice,
  String? reason,
}) =>
    SalesOrderDraft(
      id: id,
      orderNumber: id == null ? null : 'SO-00003',
      orderDate: DateTime(2026, 11, 15),
      customerId: customer,
      warehouseId: warehouse,
      currencyId: 1,
      paymentMethod: payment,
      sourceQuotationId: quotation,
      sourceQuotationNumber: quotationNumber,
      convertedToInvoiceId: invoice,
      convertedToInvoiceNumber: invoice == null ? null : 'INV-000900',
      cancelReason: reason,
      status: status,
      lines: lines ?? sampleDocLines(),
    );

Widget _form(
  FakeOrderRepo repo,
  SalesOrderDraft d, {
  bool canApprove = true,
  bool canConvert = true,
  bool canCancel = true,
  bool canEdit = true,
  ValueChanged<int>? onQuotation,
  ValueChanged<int>? onInvoice,
}) =>
    SalesOrderFormPicpos(
      repository: repo,
      lookups: kDocLookups,
      initial: d,
      canApprove: canApprove,
      canConvert: canConvert,
      canCancel: canCancel,
      canEdit: canEdit,
      onOpenQuotation: onQuotation,
      onOpenInvoice: onInvoice,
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

List<SalesDocumentLine> _many(int n) => [
      for (var i = 0; i < n; i++)
        SalesDocumentLine(
          productId: i + 1,
          productName: 'صنف رقم ${i + 1}',
          quantity: 1,
          unitPrice: 10,
          taxRate: 16,
        ),
    ];

void main() {
  setUpAll(loadDocFonts);

  group('B2 التحقق', () {
    testWidgets('بلا عميل ولا أصناف ولا دفع: رسائل تحت الحقول والزر معطَّل وملخّص كل الأسباب',
        (tester) async {
      await pumpDocForm(
          tester,
          _form(FakeOrderRepo(),
              _draft(lines: const [], customer: null, payment: null)));
      expect(_in('picpos_doc_note_customer', find.text('اختر العميل.')),
          findsOneWidget);
      expect(_in('picpos_doc_note_payment', find.text('اختر طريقة الدفع.')),
          findsOneWidget);
      expect(_in('picpos_doc_note_lines', find.text('أضف صنفاً واحداً على الأقل.')),
          findsOneWidget);
      expect(_enabled(tester, 'so_approve'), isFalse);
      final summary = find.byKey(const Key('picpos_doc_blockers'));
      expect(summary, findsOneWidget);
      for (final t in [
        'اختر العميل.',
        'اختر طريقة الدفع.',
        'أضف صنفاً واحداً على الأقل.'
      ]) {
        expect(find.descendant(of: summary, matching: find.text(t)), findsOneWidget,
            reason: t);
      }
      // نجمةُ العميل (نصاً) والمخزن.
      expect(find.text('العميل *'), findsOneWidget);
    });

    testWidgets('بلا مخزن: رسالةٌ تحت المخزن', (tester) async {
      await pumpDocForm(tester,
          _form(FakeOrderRepo(), _draft(warehouse: null)));
      expect(_in('picpos_doc_note_warehouse', find.text('اختر المستودع.')),
          findsOneWidget);
    });

    testWidgets('بلا طريقة دفع: تُحفَظ مسودةً ولا تُعتمد', (tester) async {
      final repo = FakeOrderRepo();
      await pumpDocForm(tester, _form(repo, _draft(payment: null)));
      expect(_enabled(tester, 'so_approve'), isFalse);
      expect(_enabled(tester, 'so_save_draft'), isTrue);
      await tester.tap(find.byKey(const Key('so_save_draft')));
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(1));
      expect(repo.approvals, isEmpty);
    });

    testWidgets('خطأ المستودع نصٌّ مفهوم لا الاستثناء الخام', (tester) async {
      final repo = FakeOrderRepo()..approveError = Exception('boom-raw');
      await pumpDocForm(tester, _form(repo, _draft()));
      await tester.tap(find.byKey(const Key('so_approve')));
      await tester.pumpAndSettle();
      expect(repo.approvals, hasLength(1));
      expect(find.textContaining('boom-raw'), findsNothing);
      expect(find.textContaining('تعذّر إكمال العملية'), findsOneWidget);
    });

    testWidgets('لا نصَّ حجزٍ في النموذج (قرار الشركة 24/11/2026: بلا حجز)', (tester) async {
      await pumpDocForm(tester, _form(FakeOrderRepo(), _draft()));
      expect(find.byKey(const Key('so_stock_note')), findsNothing);
      expect(find.textContaining('يُحجز'), findsNothing);
    });
  });

  group('B3 المصدر والتدفق والحالات', () {
    testWidgets('«رقم طلب البيع» ظاهر مع «يُولَّد عند الحفظ»', (tester) async {
      await pumpDocForm(tester, _form(FakeOrderRepo(), _draft()));
      expect(find.text('رقم طلب البيع'), findsOneWidget);
      expect(find.text('يُولَّد عند الحفظ'), findsOneWidget);
    });

    testWidgets('طلب مشتق: QUOT ظاهر وقابل للنقر مع شريط التدفق', (tester) async {
      int? opened;
      await pumpDocForm(
        tester,
        _form(FakeOrderRepo(),
            _draft(id: 3, quotation: 12, quotationNumber: 'QUOT-0001586'),
            onQuotation: (i) => opened = i),
      );
      expect(find.byKey(const Key('so_flow_strip')), findsOneWidget);
      expect(_in('so_flow_quotation', find.text('QUOT-0001586')), findsOneWidget);
      await tester.tap(find.byKey(const Key('so_flow_quotation')));
      expect(opened, 12);
    });

    testWidgets('طلب مباشر: لا شريط تدفق', (tester) async {
      await pumpDocForm(tester, _form(FakeOrderRepo(), _draft(id: 3)));
      expect(find.byKey(const Key('so_flow_strip')), findsNothing);
    });

    testWidgets('بلا صلاحية: الأزرار غير موجودة (اعتماد/تحويل/إلغاء/تعديل)',
        (tester) async {
      await pumpDocForm(
          tester,
          _form(FakeOrderRepo(), _draft(id: 3),
              canApprove: false, canConvert: false, canCancel: false));
      for (final k in ['so_approve', 'so_approve_convert', 'so_cancel']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
      expect(find.byKey(const Key('so_save_draft')), findsOneWidget);

      await pumpDocForm(tester,
          _form(FakeOrderRepo(), _draft(id: 3, status: 'confirmed'), canConvert: false));
      expect(find.byKey(const Key('so_convert_invoice')), findsNothing);

      await pumpDocForm(
          tester, _form(FakeOrderRepo(), _draft(id: 3), canEdit: false));
      expect(find.byKey(const Key('so_save_draft')), findsNothing);
      expect(find.byKey(const Key('so_approve')), findsNothing);
    });

    testWidgets('مسودة: اعتماد وتحويل لمن يملك الصلاحيتين', (tester) async {
      final repo = FakeOrderRepo();
      await pumpDocForm(tester, _form(repo, _draft()));
      expect(find.byKey(const Key('so_convert_invoice')), findsNothing,
          reason: 'التحويل من معتمد فقط');
      await tester.tap(find.byKey(const Key('so_approve_convert')));
      await tester.pumpAndSettle();
      expect(repo.approvals, hasLength(1));
      expect(repo.conversions, [41]);
      expect(_in('so_status_chip', find.text('محوَّل إلى فاتورة')), findsOneWidget);
    });

    testWidgets('محوَّل: رقم الفاتورة قابل للنقر ولا أزرار إجراء', (tester) async {
      int? opened;
      await pumpDocForm(
        tester,
        _form(FakeOrderRepo(),
            _draft(id: 3, status: 'delivered', invoice: 900),
            onInvoice: (i) => opened = i),
      );
      expect(_in('so_flow_invoice', find.text('INV-000900')), findsOneWidget);
      await tester.tap(find.byKey(const Key('so_flow_invoice')));
      expect(opened, 900);
      for (final k in ['so_approve', 'so_convert_invoice', 'so_cancel', 'so_save_draft']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
    });

    testWidgets('ملغى: قراءة فقط مع السبب', (tester) async {
      await pumpDocForm(
        tester,
        _form(FakeOrderRepo(),
            _draft(id: 3, status: 'cancelled', reason: 'طلب العميل')),
      );
      expect(_in('so_cancel_banner', find.textContaining('طلب العميل')),
          findsOneWidget);
      expect(_in('so_status_chip', find.text('ملغى')), findsOneWidget);
      expect(find.byKey(picposDocSearchKey), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const Key('so_notes'))).enabled,
          isFalse);
      for (final k in ['so_approve', 'so_convert_invoice', 'so_cancel', 'so_save_draft']) {
        expect(find.byKey(Key(k)), findsNothing, reason: k);
      }
    });

    testWidgets('الإلغاء بسببٍ إلزامي ثم يمرَّر للمنفذ', (tester) async {
      final repo = FakeOrderRepo();
      await pumpDocForm(tester, _form(repo, _draft(id: 3)));
      await tester.tap(find.byKey(const Key('so_cancel')));
      await tester.pumpAndSettle();
      // بلا سبب: التأكيد معطَّل.
      expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('picpos_doc_cancel_confirm')))
              .onPressed,
          isNull);
      await tester.enterText(
          find.byKey(const Key('picpos_doc_cancel_reason')), 'تكرار الطلب');
      await tester.pump();
      await tester.tap(find.byKey(const Key('picpos_doc_cancel_confirm')));
      await tester.pumpAndSettle();
      expect(repo.cancels, [(id: 3, reason: 'تكرار الطلب')]);
      expect(_in('so_status_chip', find.text('ملغى')), findsOneWidget);
      expect(_in('so_cancel_banner', find.textContaining('تكرار الطلب')),
          findsOneWidget);
    });

    testWidgets('النقر المزدوج على «تحويل» ⇒ نداءٌ واحد', (tester) async {
      final repo = FakeOrderRepo()..convertGate = Completer<void>();
      await pumpDocForm(
          tester, _form(repo, _draft(id: 3, status: 'confirmed')));
      await tester.tap(find.byKey(const Key('so_convert_invoice')));
      await tester.tap(find.byKey(const Key('so_convert_invoice')),
          warnIfMissed: false);
      await tester.pump();
      repo.convertGate!.complete();
      await tester.pumpAndSettle();
      expect(repo.conversions, [3]);
    });
  });

  group('B4 الإدخال', () {
    testWidgets('المخزن مقفل بعد سطر، و«تغيير المخزن» بتأكيد يمسح الأسطر',
        (tester) async {
      await pumpDocForm(tester, _form(FakeOrderRepo(), _draft()));
      DropdownButton<int> wh() => tester
          .widget<DropdownButton<int>>(_in('so_warehouse', find.byType(DropdownButton<int>)));
      expect(wh().onChanged, isNull);
      expect(find.byKey(const Key('so_change_warehouse')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('so_change_warehouse')));
      await tester.tap(find.byKey(const Key('so_change_warehouse')));
      await tester.pumpAndSettle();
      // التراجعُ يُبقي الأسطر.
      await tester.tap(find.byKey(const Key('picpos_doc_confirm_no')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_doc_row_0')), findsOneWidget);
      await tester.tap(find.byKey(const Key('so_change_warehouse')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picpos_doc_confirm_yes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_doc_row_0')), findsNothing);
      expect(wh().onChanged, isNotNull);
      expect(find.byKey(const Key('so_change_warehouse')), findsNothing);
    });

    testWidgets('إضافة بالباركود ثم Enter ⇒ التركيز على الكمية', (tester) async {
      await pumpDocForm(tester, _form(FakeOrderRepo(), _draft(lines: const [])));
      await tester.showKeyboard(find.byKey(picposDocSearchKey));
      await tester.enterText(find.byKey(picposDocSearchKey), '6001');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picpos_doc_row_0')), findsOneWidget);
      final qty = tester
          .widget<TextField>(_in('picpos_doc_qty_0', find.byType(TextField)));
      expect(qty.focusNode!.hasFocus, isTrue);
    });

    testWidgets('Enter: كمية ← سعر ← خصم ← البحث', (tester) async {
      await pumpDocForm(tester, _form(FakeOrderRepo(), _draft()));
      FocusNode node(String key) => tester
          .widget<TextField>(_in(key, find.byType(TextField)))
          .focusNode!;
      await tester.showKeyboard(_in('picpos_doc_qty_0', find.byType(TextField)));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(node('picpos_doc_price_0').hasFocus, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(node('picpos_doc_disc_0').hasFocus, isTrue);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      final search = tester.widget<TextField>(find.byKey(picposDocSearchKey));
      expect(search.focusNode!.hasFocus, isTrue);
    });

    testWidgets('F2 يركّز البحث، وF9 يعتمد (أو يعرض الأسباب)', (tester) async {
      final repo = FakeOrderRepo();
      await pumpDocForm(tester, _form(repo, _draft()));
      await tester.showKeyboard(find.byKey(const Key('so_customer_ref')));
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pump();
      expect(
          tester.widget<TextField>(find.byKey(picposDocSearchKey)).focusNode!.hasFocus,
          isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pumpAndSettle();
      expect(repo.approvals, hasLength(1));

      final repo2 = FakeOrderRepo();
      await pumpDocForm(tester, _form(repo2, _draft(payment: null)));
      await tester.showKeyboard(find.byKey(const Key('so_customer_ref')));
      await tester.sendKeyEvent(LogicalKeyboardKey.f9);
      await tester.pump();
      expect(repo2.approvals, isEmpty);
      expect(_in('picpos_doc_message', find.textContaining('اختر طريقة الدفع.')),
          findsOneWidget);
    });

    testWidgets('100 سطر: العنوان والشريط ثابتان بعد التمرير', (tester) async {
      final shot = await pumpDocForm(
          tester, _form(FakeOrderRepo(), _draft(lines: _many(100))),
          height: 800);
      final header = find.byKey(const Key('picpos_doc_table_header'));
      final before = tester.getTopLeft(header);
      final rows = find.byKey(const Key('picpos_doc_rows_scroll'));
      final scrollable =
          tester.state<ScrollableState>(find.descendant(of: rows, matching: find.byType(Scrollable)).first);
      scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
      await tester.pump();
      expect(scrollable.position.pixels, greaterThan(0));
      expect(tester.getTopLeft(header), before);
      expect(find.text('الإجمالي شامل الضريبة'), findsOneWidget);
      final bar = find.byKey(const Key('picpos_doc_totals_bar'));
      expect(tester.getBottomLeft(bar).dy, tester.getBottomLeft(find.byKey(shot)).dy);
      expect(_in('picpos_doc_count', find.text('100')), findsOneWidget);
      // 100 × 10 = 1000 + ضريبة 160 = 1,160.000
      expect(_in('picpos_doc_grand', find.textContaining('1,160.000')),
          findsOneWidget);
    });

    testWidgets('824 × 1.5: مؤشّر التمرير ظاهر وأيقونة الحذف ضمن الحدود بعد التمرير',
        (tester) async {
      final overflows = <String>[];
      await pumpDocForm(tester, _form(FakeOrderRepo(), _draft()),
          width: 824, height: 1200, textScale: 1.5, overflows: overflows);
      expect(overflows, isEmpty, reason: '$overflows');
      final viewport = find.byKey(const Key('picpos_doc_table_scroll'));
      expect(viewport, findsOneWidget);
      expect(find.byType(Scrollbar), findsWidgets);
      final del = find.byKey(const Key('picpos_doc_del_0'));
      await tester.ensureVisible(del);
      await tester.pump();
      final v = tester.getRect(viewport);
      final r = tester.getRect(del);
      expect(r.left, greaterThanOrEqualTo(v.left - 0.5));
      expect(r.right, lessThanOrEqualTo(v.right + 0.5));
    });
  });

  group('لقطات', () {
    testWidgets('طلب البيع: حالات ومقاسات', (tester) async {
      Future<void> snap(String name, Widget form,
          {double w = 1366,
          double scale = 1.0,
          double h = 1000,
          TextDirection dir = TextDirection.rtl}) async {
        final s = await pumpDocForm(tester, form,
            width: w, height: h, textScale: scale, direction: dir);
        await snapDoc(tester, s, 'sales_order', name);
      }

      final repo = FakeOrderRepo();
      await snap('b_empty_1366',
          _form(repo, _draft(lines: const [], customer: null, payment: null)));
      await snap('b_lines_1366', _form(repo, _draft()));
      await snap('b_lines_1024', _form(repo, _draft()), w: 1024);
      await snap('b_lines_824', _form(repo, _draft()), w: 824, h: 1500);
      await snap('b_lines_1366_x1.25', _form(repo, _draft()), scale: 1.25, h: 1150);
      await snap('b_lines_1366_x1.5', _form(repo, _draft()), scale: 1.5, h: 1800);
      await snap('b_lines_824_x1.5', _form(repo, _draft()), w: 824, scale: 1.5, h: 2600);
      await snap('b_lines_1366_ltr', _form(repo, _draft()), dir: TextDirection.ltr);
      await snap('b_derived_1366',
          _form(repo, _draft(id: 3, quotation: 12, quotationNumber: 'QUOT-0001586', status: 'confirmed')));
      await snap(
          'b_converted_1366',
          _form(
              repo,
              _draft(
                  id: 3,
                  quotation: 12,
                  quotationNumber: 'QUOT-0001586',
                  status: 'delivered',
                  invoice: 900)));
      await snap('b_cancelled_1366',
          _form(repo, _draft(id: 3, status: 'cancelled', reason: 'طلب العميل')));
      await snap('b_100_lines_1366', _form(repo, _draft(lines: _many(100))), h: 900);
      // حوار الإلغاء.
      final s = await pumpDocForm(tester, _form(repo, _draft(id: 3)),
          width: 1366, height: 1000);
      await tester.tap(find.byKey(const Key('so_cancel')));
      await tester.pumpAndSettle();
      await snapDocRoot(tester, 'sales_order', 'b_cancel_dialog_1366');
      expect(s, isNotNull);
    });
  });
}
