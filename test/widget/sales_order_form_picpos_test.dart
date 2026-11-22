// شاشةُ طلب البيع (PicPos): الحسابُ، «مباشر/من عرض سعر»، حارسُ فقد البيانات،
// عرضُ الحاوية ١١٦٦ و٨٢٤ بخطّ ١٫٣ (بلا فيض)، RTL/LTR، والتحويل إلى فاتورة.
// بخطّ Cairo الحقيقيّ (الخطُّ الافتراضيُّ يخفي الفيض). ولقطاتُ PNG حين
// `SCHEMA201_UI_SNAPSHOTS=1` إلى `D:\qa\schema201_ui\sales_order\`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/dirty_screens_registry.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/sales_order_form_picpos.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/sales_order_form_repository.dart';

import '../helpers/sales_doc_form_harness.dart';

class _FakeRepo implements SalesOrderFormRepository {
  final saves = <SalesOrderDraft>[];
  final approvals = <SalesOrderDraft>[];
  final conversions = <int>[];

  @override
  Future<SalesOrderDraft> saveDraft(SalesOrderDraft d) async {
    saves.add(d);
    return d.copyWith(id: d.id ?? 41, orderNumber: 'SO-00041');
  }

  @override
  Future<SalesOrderDraft> approve(SalesOrderDraft d) async {
    approvals.add(d);
    return d.copyWith(id: d.id ?? 41, orderNumber: 'SO-00041', status: 'confirmed');
  }

  @override
  Future<int> convertToInvoice(int orderId) async {
    conversions.add(orderId);
    return 900;
  }
}

SalesOrderDraft _draft({
  List<SalesDocumentLine>? lines,
  int? customer = 7,
  int? quotation,
  String status = 'draft',
  int? id,
  bool inclusive = false,
}) =>
    SalesOrderDraft(
      id: id,
      orderDate: DateTime(2026, 11, 15),
      customerId: customer,
      warehouseId: 2,
      currencyId: 1,
      sourceQuotationId: quotation,
      status: status,
      pricesIncludeTax: inclusive,
      lines: lines ?? sampleDocLines(),
    );

Widget _form(
  _FakeRepo repo,
  SalesOrderDraft d, {
  DirtyScreensRegistry? registry,
  ValueChanged<int>? onInvoice,
  bool touch = false,
  bool inclusive = false,
}) =>
    SalesOrderFormPicpos(
      repository: repo,
      lookups: docLookups(inclusive: inclusive),
      initial: d,
      dirtyRegistry: registry,
      onInvoiceCreated: onInvoice,
      touchMode: touch,
    );

Finder _in(String key, Finder what) =>
    find.descendant(of: find.byKey(Key(key)), matching: what);

void main() {
  setUpAll(loadDocFonts);

  group('الحساب', () {
    testWidgets('الإجماليات من الدالة المشتركة بثلاث خانات', (tester) async {
      await pumpDocForm(tester, _form(_FakeRepo(), _draft()));
      expect(_in('picpos_doc_subtotal', find.text('1865.000')), findsOneWidget);
      expect(_in('picpos_doc_discount', find.text('- 15.000')), findsOneWidget);
      expect(_in('picpos_doc_tax', find.text('296.000')), findsOneWidget);
      expect(_in('picpos_doc_grand', find.textContaining('2146.000')),
          findsOneWidget);
      expect(_in('picpos_doc_count', find.text('3')), findsOneWidget);
      // إجماليُّ السطر الثاني: ٣٠٠ − ٥٪ + ١٦٪ = ٣٣٠٫٦٠٠.
      expect(_in('picpos_doc_row_1', find.text('330.600')), findsOneWidget);
    });

    testWidgets('تعديلُ الكمية يعيد الحساب', (tester) async {
      await pumpDocForm(tester, _form(_FakeRepo(), _draft()));
      await tester.enterText(
          _in('picpos_doc_qty_0', find.byType(TextField)), '40');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      // ١٠٠٠ + ٢٨٥ + ١٠٦٥ = ٢٣٥٠ صافياً، ضريبته ٣٧٦ ⇒ ٢٧٢٦٫٠٠٠.
      expect(_in('picpos_doc_grand', find.textContaining('2726.000')),
          findsOneWidget);
    });

    testWidgets('إعدادُ شمول الضريبة من النظام: السعرُ يحوي الضريبة',
        (tester) async {
      final one = [
        const SalesDocumentLine(
          productId: 1,
          productName: 'صنف',
          quantity: 10,
          unitPrice: 11.4,
          taxRate: 14,
        ),
      ];
      await pumpDocForm(
          tester, _form(_FakeRepo(), _draft(lines: one), inclusive: true));
      expect(_in('picpos_doc_grand', find.textContaining('114.000')),
          findsOneWidget);
      expect(_in('picpos_doc_tax', find.text('14.000')), findsOneWidget);
    });
  });

  group('نوع الطلب بلا عمود', () {
    testWidgets('مباشر حين لا رابطَ لعرض سعر', (tester) async {
      await pumpDocForm(tester, _form(_FakeRepo(), _draft()));
      expect(_in('so_order_type', find.text('مباشر')), findsOneWidget);
    });

    testWidgets('من عرض سعر حين يوجد الرابط', (tester) async {
      await pumpDocForm(tester, _form(_FakeRepo(), _draft(quotation: 12)));
      expect(_in('so_order_type', find.text('من عرض سعر')), findsOneWidget);
      expect(_in('so_order_type', find.text('مباشر')), findsNothing);
    });
  });

  group('حارس فقد البيانات', () {
    testWidgets('نظيفةً لا تسأل، ومتّسخةً تسأل ويمكن البقاء أو التجاهل',
        (tester) async {
      final registry = DirtyScreensRegistry();
      await pumpDocForm(
          tester, _form(_FakeRepo(), _draft(), registry: registry));
      expect(registry.hasDirty(screenIndex: kSalesOrderFormDirtyScreenIndex),
          isFalse);

      await tester.enterText(find.byKey(const Key('so_customer_ref')), 'PO-1');
      await tester.pump();
      expect(registry.hasDirty(screenIndex: kSalesOrderFormDirtyScreenIndex),
          isTrue);

      var stay = registry.confirmCloseScreen(kSalesOrderFormDirtyScreenIndex);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picpos_doc_discard_stay')));
      await tester.pumpAndSettle();
      expect(await stay, isFalse);
      expect(registry.hasDirty(screenIndex: kSalesOrderFormDirtyScreenIndex),
          isTrue);

      stay = registry.confirmCloseScreen(kSalesOrderFormDirtyScreenIndex);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picpos_doc_discard_confirm')));
      await tester.pumpAndSettle();
      expect(await stay, isTrue);
    });

    testWidgets('بعد الحفظ لا تُسأل، وتُسجَّل عند الإغلاق', (tester) async {
      final registry = DirtyScreensRegistry();
      final repo = _FakeRepo();
      await pumpDocForm(tester, _form(repo, _draft(), registry: registry));
      await tester.enterText(find.byKey(const Key('so_notes')), 'عاجل');
      await tester.pump();
      await tester.tap(find.byKey(const Key('so_save_draft')));
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(1));
      expect(repo.saves.single.notes, 'عاجل');
      expect(registry.hasDirty(screenIndex: kSalesOrderFormDirtyScreenIndex),
          isFalse);

      await tester.pumpWidget(const SizedBox());
      expect(registry.hasDirty(), isFalse); // dispose يفكّ التسجيل
    });

    testWidgets('زر رجوع يسأل حين متّسخة ولا يخرج عند البقاء', (tester) async {
      var left = 0;
      final repo = _FakeRepo();
      await pumpDocForm(
        tester,
        SalesOrderFormPicpos(
          repository: repo,
          lookups: kDocLookups,
          initial: _draft(),
          onCancel: () => left++,
        ),
      );
      await tester.tap(find.byKey(const Key('so_back')));
      await tester.pump();
      expect(left, 1); // نظيفة: يخرج فوراً
      await tester.enterText(find.byKey(const Key('so_notes')), 'x');
      await tester.pump();
      await tester.tap(find.byKey(const Key('so_back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picpos_doc_discard_stay')));
      await tester.pumpAndSettle();
      expect(left, 1);
    });
  });

  group('الإجراءات', () {
    testWidgets('الاعتماد يُمنع بلا عميل ولا يستدعي المستودع', (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(tester, _form(repo, _draft(customer: null)));
      await tester.tap(find.byKey(const Key('so_approve')));
      await tester.pump();
      expect(repo.approvals, isEmpty);
      expect(find.text('اختر العميل.'), findsOneWidget);
    });

    testWidgets('اعتمادٌ صالح يستدعي المستودع ويحدّث الحالة', (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(tester, _form(repo, _draft()));
      await tester.tap(find.byKey(const Key('so_approve')));
      await tester.pumpAndSettle();
      expect(repo.approvals, hasLength(1));
      expect(_in('so_status_chip', find.text('مؤكد')), findsOneWidget);
      expect(find.text('SO-00041'), findsOneWidget);
    });

    testWidgets('زرُّ التحويل إلى فاتورة حسب الحالة', (tester) async {
      final repo = _FakeRepo();
      int? made;
      await pumpDocForm(
          tester, _form(repo, _draft(id: 3), onInvoice: (i) => made = i));
      expect(find.byKey(const Key('so_convert_invoice')), findsOneWidget);
      await tester.tap(find.byKey(const Key('so_convert_invoice')));
      await tester.pumpAndSettle();
      expect(repo.conversions, [3]);
      expect(made, 900);
      expect(_in('so_status_chip', find.text('مفوتر')), findsOneWidget);
      expect(find.byKey(const Key('so_convert_invoice')), findsNothing);
    });

    testWidgets('لا زرَّ تحويل لطلبٍ مفوتَر أو ملغى', (tester) async {
      for (final s in ['delivered', 'cancelled']) {
        await pumpDocForm(
            tester, _form(_FakeRepo(), _draft(status: s, id: 3)));
        expect(find.byKey(const Key('so_convert_invoice')), findsNothing,
            reason: s);
        expect(
            tester
                .widget<FilledButton>(find.descendant(
                    of: find.byKey(const Key('so_approve')),
                    matching: find.byWidgetPredicate((w) => w is FilledButton)))
                .onPressed,
            isNull,
            reason: s);
      }
    });
  });

  group('التخطيط', () {
    for (final width in [1166.0, 824.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('حاوية $width بخط $scale بلا فيض (RTL وLTR)',
            (tester) async {
          for (final dir in [TextDirection.rtl, TextDirection.ltr]) {
            final overflows = <String>[];
            await pumpDocForm(
              tester,
              _form(_FakeRepo(), _draft()),
              width: width,
              textScale: scale,
              direction: dir,
              overflows: overflows,
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(overflows, isEmpty, reason: '$dir $overflows');
          }
        });
      }
    }

    // قرار المالك (P0): الشريطُ السفليُّ يملأ عرضَ الحاوية لا عرضَ محتواه.
    for (final width in [1366.0, 824.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('الشريط السفلي يملأ عرض الحاوية $width بخط $scale',
            (tester) async {
          final overflows = <String>[];
          final shot = await pumpDocForm(
            tester,
            _form(_FakeRepo(), _draft()),
            width: width,
            textScale: scale,
            overflows: overflows,
          );
          final bar = find.byKey(const Key('picpos_doc_totals_bar'));
          expect(tester.renderObject<RenderBox>(bar).size.width, width);
          // ثابتٌ أسفل الصفحة: حافتُه السفلى = حافةُ الحاوية السفلى.
          expect(tester.getBottomLeft(bar).dy,
              tester.getBottomLeft(find.byKey(shot)).dy);
          expect(tester.takeException(), isNull);
          expect(overflows, isEmpty, reason: '$overflows');
        });
      }
    }

    testWidgets('الاتجاه: بطاقة العميل على اليمين في RTL وعلى اليسار في LTR',
        (tester) async {
      Future<double> customerLeft(TextDirection dir) async {
        await pumpDocForm(tester, _form(_FakeRepo(), _draft()),
            direction: dir);
        final c = tester.getTopLeft(find.byKey(const Key('so_customer_card')));
        final o = tester.getTopLeft(find.byKey(const Key('so_order_card')));
        return c.dx - o.dx;
      }

      expect(await customerLeft(TextDirection.rtl), greaterThan(0));
      expect(await customerLeft(TextDirection.ltr), lessThan(0));
    });

    testWidgets('عند ٨٢٤ تتكدّس البطاقتان، وتُعرَض الأسطر كلها', (tester) async {
      await pumpDocForm(tester, _form(_FakeRepo(), _draft()), width: 824);
      final c = tester.getTopLeft(find.byKey(const Key('so_customer_card')));
      final o = tester.getTopLeft(find.byKey(const Key('so_order_card')));
      expect(o.dy, greaterThan(c.dy));
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(Key('picpos_doc_row_$i')), findsOneWidget);
      }
    });
  });

  group('لقطات', () {
    testWidgets('فارغ وبأسطر وتحويل بالمقاسات الثلاثة', (tester) async {
      Future<void> snap(String name, Widget form,
          {double w = 1366,
          double scale = 1.0,
          double h = 1000,
          TextDirection dir = TextDirection.rtl}) async {
        final s = await pumpDocForm(tester, form,
            width: w, height: h, textScale: scale, direction: dir);
        await snapDoc(tester, s, 'sales_order', name);
      }

      final repo = _FakeRepo();
      await snap('empty_1366', _form(repo, _draft(lines: const [], customer: null)));
      await snap('lines_1366', _form(repo, _draft()));
      await snap('lines_1024', _form(repo, _draft()), w: 1024);
      await snap('lines_1366_x1.3', _form(repo, _draft()), scale: 1.3, h: 1150);
      await snap('lines_824', _form(repo, _draft()), w: 824, h: 1100);
      await snap('lines_1366_ltr', _form(repo, _draft()),
          dir: TextDirection.ltr);
      await snap('convert_1366', _form(repo, _draft(id: 3, quotation: 12)));
    });
  });
}
