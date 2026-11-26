// P3-ج2 (4): واجهتا طلب البيع وعرض السعر النقيّتان: الكمية المحوَّلة/المتبقية لكل
// سطر، «محوَّل جزئياً»، التحويل الجزئي بتحديد كميات، الإلغاء بسبب (حوار إلزامي)،
// والمتابعة التجارية للعرض. ولقطاتُ الشاشة تُكتب إلى D:\qa\screens\p3c2 عند
// `P3C2_SNAPSHOTS=1` (1366 وعرض أكبر)، وبغيره تمرّ بلا كتابة.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/quotation_draft.dart';
import 'package:picpos_erp/domain/models/sales_document_line.dart';
import 'package:picpos_erp/domain/models/sales_order_draft.dart';
import 'package:picpos_erp/presentation/quotations_picpos/quotation_form_picpos.dart';
import 'package:picpos_erp/presentation/sales_orders_picpos/sales_order_form_picpos.dart';

import '../helpers/sales_doc_fakes.dart';
import '../helpers/sales_doc_form_harness.dart';

final bool _kSnap = Platform.environment['P3C2_SNAPSHOTS'] == '1';
const _kDir = r'D:\qa\screens\p3c2';

Future<void> _snap(WidgetTester tester, String name) async {
  if (!_kSnap) return;
  await tester.pump(const Duration(milliseconds: 400));
  await tester.runAsync(() async {
    final b = kDocRootShot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    final f = File('$_kDir\\$name.png');
    await f.parent.create(recursive: true);
    await f.writeAsBytes(data!.buffer.asUint8List());
  });
}

/// أسطرٌ محفوظة بمعرّفاتٍ: الأول محوَّلٌ كلياً، والثاني نصفُه، والثالث لم يُحوَّل.
List<SalesDocumentLine> _lines({List<double> converted = const [20, 10, 0]}) {
  final base = sampleDocLines();
  return [
    for (var i = 0; i < base.length; i++)
      SalesDocumentLine(
        productId: base[i].productId,
        productName: base[i].productName,
        sku: base[i].sku,
        quantity: base[i].quantity,
        unitPrice: base[i].unitPrice,
        unitName: base[i].unitName,
        discountPercent: base[i].discountPercent,
        taxRate: base[i].taxRate,
        lineId: 100 + i,
        convertedQty: converted[i],
      ),
  ];
}

SalesOrderDraft _order({
  String status = 'confirmed',
  List<double> converted = const [20, 10, 0],
}) =>
    SalesOrderDraft(
      id: 3,
      orderNumber: 'SO-00003',
      orderDate: DateTime(2026, 11, 15),
      customerId: 7,
      warehouseId: 2,
      currencyId: 1,
      paymentMethod: 'credit',
      status: status,
      convertedToInvoiceId: converted.any((c) => c > 0) ? 900 : null,
      lines: _lines(converted: converted),
    );

QuotationDraft _quote({
  String status = QuotationStatus.approved,
  List<double> converted = const [0, 0, 0],
  String? followup,
}) =>
    QuotationDraft(
      id: 21,
      quotationNumber: 'QUOT-0001586',
      quotationDate: DateTime(2026, 11, 15),
      validityDate: DateTime(2027, 1, 15),
      pricesIncludeTax: false,
      customerId: 7,
      warehouseId: 2,
      currencyId: 1,
      status: status,
      followupStatus: followup,
      lines: _lines(converted: converted),
    );

Widget _orderForm(FakeOrderRepo r, SalesOrderDraft d) =>
    SalesOrderFormPicpos(repository: r, lookups: kDocLookups, initial: d);

Widget _quoteForm(FakeQuoteRepo r, QuotationDraft d) => QuotationFormPicpos(
      repository: r,
      lookups: kDocLookups,
      initial: d,
      clock: () => DateTime(2026, 11, 20),
    );

void main() {
  setUpAll(loadDocFonts);

  Future<void> orderScreen(WidgetTester t, FakeOrderRepo repo, SalesOrderDraft d,
      {double width = 1166, List<String>? of}) async {
    await pumpDocForm(t, _orderForm(repo, d), width: width, height: 900, overflows: of);
    await t.pumpAndSettle();
  }

  group('طلب البيع', () {
    testWidgets('محوَّل جزئياً: الحالة والكمية المحوَّلة/المتبقية لكل سطر وزرُّ التحويل الجزئي',
        (t) async {
      final of = <String>[];
      final repo = FakeOrderRepo();
      await orderScreen(t, repo, _order(), of: of);
      expect(find.descendant(of: find.byKey(const Key('so_status_chip')), matching: find.text('محوَّل جزئياً')),
          findsOneWidget);
      expect(find.byKey(const Key('doc_conversion_card')), findsOneWidget);
      // السطر 2: الكمية 30، المحوَّل 10، المتبقي 20.
      final row = find.byKey(const Key('doc_conversion_row_1'));
      expect(find.descendant(of: row, matching: find.text('30')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('10')), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('20')), findsOneWidget);
      expect(find.byKey(const Key('so_convert_partial')), findsOneWidget);
      expect(of, isEmpty, reason: of.join('\n'));
      await _snap(t, 'order_partially_converted_1366');
    });

    testWidgets('لقطة عرض أكبر لطلب محوَّل جزئياً', (t) async {
      final repo = FakeOrderRepo();
      await orderScreen(t, repo, _order(), width: 1720);
      await _snap(t, 'order_partially_converted_1920');
    });

    testWidgets('حوار التحويل الجزئي: كميةٌ أكبر من المتبقي ترفض، وصحيحةٌ تُرسَل بمعرّف السطر',
        (t) async {
      final repo = FakeOrderRepo();
      await orderScreen(t, repo, _order());
      await t.tap(find.byKey(const Key('so_convert_partial')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('picpos_doc_partial_dialog')), findsOneWidget);
      // السطر الأول محوَّلٌ كلياً فلا حقلَ له؛ حقلا الثاني (100+1) والثالث (100+2).
      expect(find.byKey(const Key('partial_qty_100')), findsNothing);
      await t.enterText(find.byKey(const Key('partial_qty_101')), '25');
      await t.pump();
      expect(find.text('أكبر من المتبقي (20)'), findsOneWidget,
          reason: t.widgetList<Text>(find.byType(Text)).map((x) => x.data).whereType<String>().join(' | '));
      expect(
          t.widget<FilledButton>(find.byKey(const Key('picpos_doc_partial_confirm'))).onPressed,
          isNull);
      await _snap(t, 'order_partial_dialog_invalid_1366');
      await t.enterText(find.byKey(const Key('partial_qty_101')), '5');
      await t.enterText(find.byKey(const Key('partial_qty_102')), '0');
      await t.pump();
      await _snap(t, 'order_partial_dialog_1366');
      await t.tap(find.byKey(const Key('picpos_doc_partial_confirm')));
      await t.pumpAndSettle();
      expect(repo.partials.single.id, 3);
      expect(repo.partials.single.lines, {101: 5.0});
      // لم تُغطَّ كلُّ الأسطر ⇒ يبقى «محوَّل جزئياً» ويزداد المحوَّل إلى 15.
      expect(find.descendant(of: find.byKey(const Key('so_status_chip')), matching: find.text('محوَّل جزئياً')),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('doc_conversion_row_1')), matching: find.text('15')),
          findsNWidgets(2)); // المحوَّل 15 والمتبقي 15
    });

    testWidgets('تغطية كل المتبقي ⇒ يصير الطلب «محوَّل إلى فاتورة» (delivered)', (t) async {
      final repo = FakeOrderRepo();
      await orderScreen(t, repo, _order());
      await t.tap(find.byKey(const Key('so_convert_partial')));
      await t.pumpAndSettle();
      // الافتراضي = المتبقي كله في كل سطر.
      await t.tap(find.byKey(const Key('picpos_doc_partial_confirm')));
      await t.pumpAndSettle();
      expect(repo.partials.single.lines, {101: 20.0, 102: 15.0});
      expect(find.descendant(of: find.byKey(const Key('so_status_chip')), matching: find.text('محوَّل إلى فاتورة')),
          findsOneWidget);
      expect(find.byKey(const Key('so_convert_partial')), findsNothing);
    });

    testWidgets('الإلغاء بسبب إلزامي حتى للمفوتر جزئياً (الجزء غير المفوتر فقط)', (t) async {
      final repo = FakeOrderRepo();
      await orderScreen(t, repo, _order());
      await t.tap(find.byKey(const Key('so_cancel')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('picpos_doc_cancel_dialog')), findsOneWidget);
      expect(
          t.widget<FilledButton>(find.byKey(const Key('picpos_doc_cancel_confirm'))).onPressed,
          isNull,
          reason: 'بلا سبب ⇒ التأكيد معطَّل');
      await _snap(t, 'order_cancel_reason_dialog_1366');
      await t.enterText(find.byKey(const Key('picpos_doc_cancel_reason')), 'العميل اكتفى بما فُوتر');
      await t.pump();
      await t.tap(find.byKey(const Key('picpos_doc_cancel_confirm')));
      await t.pumpAndSettle();
      expect(repo.cancels.single.reason, 'العميل اكتفى بما فُوتر');
    });

    testWidgets('المفوترُ كلياً: لا إلغاء ولا تحويل جزئي', (t) async {
      final repo = FakeOrderRepo();
      await orderScreen(t, repo, _order(status: 'delivered', converted: [20, 30, 15]));
      expect(find.byKey(const Key('so_cancel')), findsNothing);
      expect(find.byKey(const Key('so_convert_partial')), findsNothing);
    });

    testWidgets('الحقائق النقية: delivered فقط عند التغطية الكاملة', (t) async {
      expect(_order().isPartiallyInvoiced, isTrue);
      expect(_order(converted: [20, 30, 15]).isPartiallyInvoiced, isFalse);
      expect(_order(converted: [0, 0, 0]).isPartiallyInvoiced, isFalse);
      expect(_order(converted: [0, 0, 0]).canConvertToInvoice, isTrue);
      expect(_order().canConvertToInvoice, isTrue);
    });
  });

  group('عرض السعر', () {
    Future<void> quoteScreen(WidgetTester t, FakeQuoteRepo repo, QuotationDraft d,
        {double width = 1166, List<String>? of}) async {
      await pumpDocForm(t, _quoteForm(repo, d), width: width, height: 900, overflows: of);
      await t.pumpAndSettle();
    }

    testWidgets('المتابعة التجارية: ثلاث قيم بمسارٍ منفصل، والضغط على المختار يمسحها', (t) async {
      final of = <String>[];
      final repo = FakeQuoteRepo();
      await quoteScreen(t, repo, _quote(followup: 'sent'), of: of);
      expect(find.byKey(const Key('q_followup')), findsOneWidget);
      expect(t.widget<ChoiceChip>(find.byKey(const Key('q_followup_sent'))).selected, isTrue);
      await _snap(t, 'quotation_followup_sent_1366');
      await t.ensureVisible(find.byKey(const Key('q_followup_accepted')));
      await t.tap(find.byKey(const Key('q_followup_accepted')));
      await t.pumpAndSettle();
      expect(repo.followups.last, (id: 21, value: 'accepted'));
      await t.ensureVisible(find.byKey(const Key('q_followup_accepted')));
      await t.tap(find.byKey(const Key('q_followup_accepted')));
      await t.pumpAndSettle();
      expect(repo.followups.last, (id: 21, value: null));
      expect(of, isEmpty, reason: of.join('\n'));
    });

    testWidgets('لقطة عرض أكبر لعرض بمتابعة تجارية', (t) async {
      await quoteScreen(t, FakeQuoteRepo(), _quote(followup: 'accepted'), width: 1720);
      await _snap(t, 'quotation_followup_accepted_1920');
    });

    testWidgets('المتابعة لا تُشترط للتحويل: زرُّ التحويل متاحٌ بلا متابعة', (t) async {
      await quoteScreen(t, FakeQuoteRepo(), _quote());
      expect(find.byKey(const Key('q_to_order')), findsOneWidget);
      expect(find.byKey(const Key('q_to_order_partial')), findsOneWidget);
    });

    testWidgets('تحويل جزئي إلى طلب: الحوار والمتبقي ثم الإرسال بمعرّفات السطور', (t) async {
      final repo = FakeQuoteRepo();
      await quoteScreen(t, repo, _quote(converted: [5, 0, 0]));
      expect(find.descendant(of: find.byKey(const Key('q_status_chip')), matching: find.text('محوَّل جزئياً')),
          findsOneWidget);
      await _snap(t, 'quotation_partially_converted_1366');
      await t.tap(find.byKey(const Key('q_to_order_partial')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('picpos_doc_partial_dialog')), findsOneWidget);
      await _snap(t, 'quotation_to_order_dialog_1366');
      await t.enterText(find.byKey(const Key('partial_qty_100')), '16');
      await t.pump();
      expect(find.text('أكبر من المتبقي (15)'), findsOneWidget);
      await t.enterText(find.byKey(const Key('partial_qty_100')), '10');
      await t.enterText(find.byKey(const Key('partial_qty_101')), '0');
      await t.enterText(find.byKey(const Key('partial_qty_102')), '0');
      await t.pump();
      await t.tap(find.byKey(const Key('picpos_doc_partial_confirm')));
      await t.pumpAndSettle();
      expect(repo.partialToOrder.single.id, 21);
      expect(repo.partialToOrder.single.lines, {100: 10.0});
      // 5 + 10 = 15 من 20 ⇒ ما زال محوَّلاً جزئياً (ليس «محوَّلاً»).
      expect(find.descendant(of: find.byKey(const Key('q_status_chip')), matching: find.text('محوَّل جزئياً')),
          findsOneWidget);
    });

    testWidgets('إلغاء العرض: السبب إلزامي', (t) async {
      final repo = FakeQuoteRepo();
      await quoteScreen(t, repo, _quote());
      await t.tap(find.byKey(const Key('q_cancel')));
      await t.pumpAndSettle();
      expect(
          t.widget<FilledButton>(find.byKey(const Key('picpos_doc_cancel_confirm'))).onPressed,
          isNull);
      await t.enterText(find.byKey(const Key('picpos_doc_cancel_reason')), 'السعر تغيّر');
      await t.pump();
      await t.tap(find.byKey(const Key('picpos_doc_cancel_confirm')));
      await t.pumpAndSettle();
      expect(repo.cancels.single.reason, 'السعر تغيّر');
    });
  });
}
