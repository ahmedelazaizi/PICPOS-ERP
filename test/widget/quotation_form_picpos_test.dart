// شاشةُ عرض السعر (PicPos): الحسابُ، مربعُ الضريبة (إعدادُ النظام ومقفل)،
// التحويل إلى طلب بيع/فاتورة، النسخ، حارسُ فقد البيانات، عرضُ الحاوية
// ١١٦٦ و٨٢٤ بخطّ ١٫٣، RTL/LTR. لقطاتُ PNG حين `SCHEMA201_UI_SNAPSHOTS=1`
// إلى `D:\qa\schema201_ui\quotation\`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/dirty_screens_registry.dart';
import 'package:picpos_erp/domain/models/quotation_draft.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/presentation/quotations_picpos/quotation_form_picpos.dart';
import 'package:picpos_erp/presentation/quotations_picpos/quotation_form_repository.dart';

import '../helpers/sales_doc_form_harness.dart';

class _FakeRepo implements QuotationFormRepository {
  final saves = <QuotationDraft>[];
  final approvals = <QuotationDraft>[];
  final toOrder = <int>[];
  final toInvoice = <int>[];
  final copies = <QuotationDraft>[];

  QuotationDraft _stamp(QuotationDraft d) =>
      d.copyWith(id: d.id ?? 21, quotationNumber: d.quotationNumber ?? 'QUOT-0001586');

  @override
  Future<QuotationDraft> saveDraft(QuotationDraft d) async {
    saves.add(d);
    return _stamp(d);
  }

  @override
  Future<QuotationDraft> saveAndApprove(QuotationDraft d) async {
    approvals.add(d);
    return _stamp(d).copyWith(status: QuotationStatus.approved);
  }

  @override
  Future<int> convertToSalesOrder(int id) async {
    toOrder.add(id);
    return 77;
  }

  @override
  Future<int> convertToInvoice(int id) async {
    toInvoice.add(id);
    return 900;
  }

  @override
  Future<QuotationDraft> copyQuotation(QuotationDraft s) async {
    copies.add(s);
    return s
        .copyForNew(
            today: DateTime(2026, 11, 16), currentPricesIncludeTax: false)
        .copyWith(id: 22, quotationNumber: 'QUOT-0001587');
  }
}

final _today = DateTime(2026, 11, 16);

QuotationDraft _draft({
  List<SalesDocumentLine>? lines,
  int? customer = 8,
  int? id,
  String status = QuotationStatus.draft,
  DateTime? validity,
  bool snapshot = false,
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
      lines: lines ?? sampleDocLines(),
    );

Widget _form(
  _FakeRepo repo,
  QuotationDraft d, {
  bool systemInclusive = false,
  DirtyScreensRegistry? registry,
  ValueChanged<int>? onOrder,
}) =>
    QuotationFormPicpos(
      repository: repo,
      lookups: docLookups(inclusive: systemInclusive),
      initial: d,
      systemTaxRate: 16,
      clock: () => _today,
      dirtyRegistry: registry,
      onSalesOrderCreated: onOrder,
    );

Finder _in(String key, Finder what) =>
    find.descendant(of: find.byKey(Key(key)), matching: what);

CheckboxListTile _taxBox(WidgetTester t) => t.widget<CheckboxListTile>(
    find.byKey(const Key('q_prices_include_tax')));

void main() {
  setUpAll(loadDocFonts);

  group('الحساب', () {
    testWidgets('الإجماليات بثلاث خانات (غير شامل)', (tester) async {
      await pumpDocForm(tester, _form(_FakeRepo(), _draft()));
      expect(_in('picpos_doc_subtotal', find.text('1865.000')), findsOneWidget);
      expect(_in('picpos_doc_discount', find.text('- 15.000')), findsOneWidget);
      expect(_in('picpos_doc_tax', find.text('296.000')), findsOneWidget);
      expect(_in('picpos_doc_grand', find.textContaining('2146.000')),
          findsOneWidget);
      expect(find.text('ضريبة المبيعات (16%)'), findsOneWidget);
    });

    testWidgets('اللقطة الشاملة: ١١٤ تبقى ١١٤ لا ١٢٩٫٩٦٠', (tester) async {
      const one = [
        SalesDocumentLine(
          productId: 1,
          productName: 'صنف',
          quantity: 10,
          unitPrice: 11.4,
          taxRate: 14,
        ),
      ];
      await pumpDocForm(
        tester,
        _form(_FakeRepo(), _draft(lines: one), systemInclusive: true),
      );
      expect(_in('picpos_doc_grand', find.textContaining('114.000')),
          findsOneWidget);
      expect(_in('picpos_doc_tax', find.text('14.000')), findsOneWidget);
    });
  });

  group('مربع «الأسعار تشمل ضريبة المبيعات»', () {
    testWidgets('يعرض إعداد النظام (مفعَّل) ولا يقبل التعديل', (tester) async {
      await pumpDocForm(
          tester, _form(_FakeRepo(), _draft(), systemInclusive: true));
      expect(_taxBox(tester).value, isTrue);
      expect(_taxBox(tester).onChanged, isNull);
      await tester.ensureVisible(find.byKey(const Key('q_prices_include_tax')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('q_prices_include_tax')));
      await tester.pump();
      expect(_taxBox(tester).value, isTrue);
    });

    testWidgets('يعرض إعداد النظام (معطَّل) ولا يقبل التعديل', (tester) async {
      await pumpDocForm(tester, _form(_FakeRepo(), _draft()));
      expect(_taxBox(tester).value, isFalse);
      await tester.ensureVisible(find.byKey(const Key('q_prices_include_tax')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('q_prices_include_tax')));
      await tester.pump();
      expect(_taxBox(tester).value, isFalse);
      expect(_taxBox(tester).onChanged, isNull);
    });

    testWidgets('عرضٌ جديد يحفظ اللقطة من النظام', (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(
          tester, _form(repo, _draft(), systemInclusive: true));
      await tester.tap(find.byKey(const Key('q_save_draft')));
      await tester.pumpAndSettle();
      expect(repo.saves.single.pricesIncludeTax, isTrue);
    });

    testWidgets('عرضٌ محفوظ يبقى على لقطته ولو تغيّر الإعداد', (tester) async {
      final repo = _FakeRepo();
      // محفوظٌ بلقطة «شامل» والنظامُ الآن «غير شامل».
      await pumpDocForm(
        tester,
        _form(repo, _draft(id: 5, snapshot: true), systemInclusive: false),
      );
      expect(_taxBox(tester).value, isTrue);
      await tester.tap(find.byKey(const Key('q_save_draft')));
      await tester.pumpAndSettle();
      expect(repo.saves.single.pricesIncludeTax, isTrue);
    });

    testWidgets('مربع «سارية حتى الانتهاء» قابلٌ للتعديل ومفعَّلٌ افتراضياً',
        (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(tester, _form(repo, _draft()));
      CheckboxListTile box() => tester.widget<CheckboxListTile>(
          find.byKey(const Key('q_valid_until_expiry')));
      expect(box().value, isTrue);
      await tester.ensureVisible(find.byKey(const Key('q_valid_until_expiry')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('q_valid_until_expiry')));
      await tester.pump();
      expect(box().value, isFalse);
      await tester.tap(find.byKey(const Key('q_save_draft')));
      await tester.pumpAndSettle();
      expect(repo.saves.single.pricesValidUntilExpiry, isFalse);
    });
  });

  group('التحويل والنسخ', () {
    testWidgets('إلى طلب بيع مرةً واحدة ثم يختفي الزر', (tester) async {
      final repo = _FakeRepo();
      int? made;
      await pumpDocForm(
          tester, _form(repo, _draft(id: 5), onOrder: (i) => made = i));
      expect(find.byKey(const Key('q_to_order')), findsOneWidget);
      await tester.tap(find.byKey(const Key('q_to_order')));
      await tester.pumpAndSettle();
      expect(repo.toOrder, [5]);
      expect(made, 77);
      expect(find.byKey(const Key('q_to_order')), findsNothing);
      expect(find.byKey(const Key('q_to_invoice')), findsNothing);
      expect(_in('q_status_chip', find.text('محوَّل إلى طلب')), findsOneWidget);
    });

    testWidgets('عرضٌ غير محفوظ يُحفَظ أولاً ثم يُحوَّل', (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(tester, _form(repo, _draft()));
      await tester.tap(find.byKey(const Key('q_to_order')));
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(1));
      expect(repo.toOrder, [21]);
    });

    testWidgets('إلى فاتورة (التحويل القائم)', (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(tester, _form(repo, _draft(id: 5)));
      await tester.tap(find.byKey(const Key('q_to_invoice')));
      await tester.pumpAndSettle();
      expect(repo.toInvoice, [5]);
      expect(_in('q_status_chip', find.text('محوَّل إلى فاتورة')),
          findsOneWidget);
    });

    testWidgets('لا تحويل لمنتهٍ أو محوَّل سابقاً', (tester) async {
      await pumpDocForm(
        tester,
        _form(_FakeRepo(), _draft(id: 5, validity: DateTime(2026, 11, 1))),
      );
      expect(find.byKey(const Key('q_to_order')), findsNothing);
      expect(find.byKey(const Key('q_expired')), findsOneWidget);

      await pumpDocForm(
        tester,
        _form(_FakeRepo(),
            _draft(id: 5, status: QuotationStatus.convertedToOrder)),
      );
      expect(find.byKey(const Key('q_to_order')), findsNothing);
      expect(find.byKey(const Key('q_save_approve')), findsOneWidget);
      expect(
          tester
              .widget<FilledButton>(find.descendant(
                  of: find.byKey(const Key('q_save_approve')),
                  matching: find.byWidgetPredicate((w) => w is FilledButton)))
              .onPressed,
          isNull);
    });

    testWidgets('نسخ العرض يعرض الصفّ الجديد برقمٍ جديد', (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(tester, _form(repo, _draft(id: 5)));
      await tester.tap(find.byKey(const Key('q_copy')));
      await tester.pumpAndSettle();
      expect(repo.copies, hasLength(1));
      expect(find.text('QUOT-0001587'), findsOneWidget);
      expect(_in('q_status_chip', find.text('مسودة')), findsOneWidget);
    });

    testWidgets('الاعتماد يُمنع بلا أسطر', (tester) async {
      final repo = _FakeRepo();
      await pumpDocForm(
          tester, _form(repo, _draft(lines: const [])));
      await tester.tap(find.byKey(const Key('q_save_approve')));
      await tester.pump();
      expect(repo.approvals, isEmpty);
      expect(find.text('أضف صنفاً واحداً على الأقل.'), findsOneWidget);
    });
  });

  group('حارس فقد البيانات', () {
    testWidgets('يسأل عند التعديل ويصمت بعد الحفظ', (tester) async {
      final registry = DirtyScreensRegistry();
      await pumpDocForm(
          tester, _form(_FakeRepo(), _draft(), registry: registry));
      expect(registry.hasDirty(screenIndex: kQuotationFormDirtyScreenIndex),
          isFalse);
      await tester.enterText(find.byKey(const Key('q_notes')), 'ملاحظة');
      await tester.pump();
      expect(registry.hasDirty(screenIndex: kQuotationFormDirtyScreenIndex),
          isTrue);

      final stay =
          registry.confirmCloseScreen(kQuotationFormDirtyScreenIndex);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('picpos_doc_discard_stay')));
      await tester.pumpAndSettle();
      expect(await stay, isFalse);

      await tester.tap(find.byKey(const Key('q_save_approve')));
      await tester.pumpAndSettle();
      expect(registry.hasDirty(screenIndex: kQuotationFormDirtyScreenIndex),
          isFalse);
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
              _form(_FakeRepo(), _draft(id: 5)),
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
            _form(_FakeRepo(), _draft(id: 5)),
            width: width,
            textScale: scale,
            overflows: overflows,
          );
          final bar = find.byKey(const Key('picpos_doc_totals_bar'));
          expect(tester.renderObject<RenderBox>(bar).size.width, width);
          expect(tester.getBottomLeft(bar).dy,
              tester.getBottomLeft(find.byKey(shot)).dy);
          expect(tester.takeException(), isNull);
          expect(overflows, isEmpty, reason: '$overflows');
        });
      }
    }

    testWidgets('الاتجاه: بطاقة الشروط على اليمين في RTL', (tester) async {
      Future<double> termsMinusNotes(TextDirection dir) async {
        await pumpDocForm(tester, _form(_FakeRepo(), _draft()),
            direction: dir);
        final t = tester.getTopLeft(find.byKey(const Key('q_terms_card')));
        final n = tester.getTopLeft(find.byKey(const Key('q_notes')));
        return t.dx - n.dx;
      }

      expect(await termsMinusNotes(TextDirection.rtl), greaterThan(0));
      expect(await termsMinusNotes(TextDirection.ltr), lessThan(0));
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
        await snapDoc(tester, s, 'quotation', name);
      }

      final repo = _FakeRepo();
      await snap('empty_1366',
          _form(repo, _draft(lines: const [], customer: null)));
      await snap('lines_1366', _form(repo, _draft(id: 5), systemInclusive: true));
      await snap('lines_1024', _form(repo, _draft(id: 5)), w: 1024);
      await snap('lines_1366_x1.3', _form(repo, _draft(id: 5)),
          scale: 1.3, h: 1150);

      await snap('lines_824', _form(repo, _draft(id: 5)), w: 824, h: 1100);
      await snap('lines_1366_ltr', _form(repo, _draft(id: 5)),
          dir: TextDirection.ltr);

      // بعد التحويل إلى طلب بيع.
      final s = await pumpDocForm(tester, _form(repo, _draft(id: 5)),
          width: 1366, height: 1000);
      await tester.tap(find.byKey(const Key('q_to_order')));
      await tester.pumpAndSettle();
      await snapDoc(tester, s, 'quotation', 'converted_1366');
    });
  });
}
