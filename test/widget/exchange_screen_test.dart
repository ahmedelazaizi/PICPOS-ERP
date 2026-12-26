// شاشة الاستبدال: ثلاث لوحات (المُرجَع · البديل · الملخّص) بلا تجاوزٍ في
// الأحجام الشائعة، وحكمُ الفرق، وإضافةُ الأسطر بالبحث، ووضعُ «بدون فاتورة».
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/returnable_line.dart';
import 'package:picpos_erp/presentation/exchange/exchange_draft.dart';
import 'package:picpos_erp/presentation/exchange/exchange_screen.dart';

ProductEntity _p(int id, String name, double price, String barcode) =>
    ProductEntity(
      id: id,
      code: 'C$id',
      name: name,
      salePrice: price,
      costPrice: price / 2,
      currentStock: 10,
      minStock: 0,
      barcode: barcode,
    );

final _products = [
  _p(1, 'قميص قديم', 100, 'BC1'),
  _p(2, 'قميص جديد', 130, 'BC2'),
  _p(3, 'قميص أرخص', 80, 'BC3'),
];

ExchangeScreenDeps _deps() => ExchangeScreenDeps(
      products: _products,
      searchInvoices: (q) async => [
        ExchangeInvoiceHit(
          id: 7,
          number: 'INV-7',
          total: 200,
          date: DateTime(2026, 1, 1),
          customerName: 'عميل',
          loadLines: () async => const [
            ReturnableLine(
              invoiceItemId: 70,
              productId: 1,
              productName: 'قميص قديم',
              soldQty: 2,
              alreadyReturnedQty: 0,
              unitPrice: 100,
              lineTotal: 200,
            ),
          ],
        ),
      ],
    );

Future<ExchangeDraft> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final draft = ExchangeDraft(taxEnabled: false, noInvoiceCap: 500);
  await tester.pumpWidget(MaterialApp(
    home: ExchangeScreen(
      draft: draft,
      deps: _deps(),
      onConfirm: (_) async => null,
    ),
  ));
  await tester.pumpAndSettle();
  return draft;
}

Future<void> _scan(WidgetTester tester, String key, String barcode) async {
  await tester.enterText(find.byKey(ValueKey(key)), barcode);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  for (final size in const [Size(1024, 768), Size(1366, 768), Size(1920, 1080)]) {
    testWidgets('بلا تجاوز ولا استثناء عند ${size.width.toInt()}', (tester) async {
      await _pump(tester, size);
      expect(tester.takeException(), isNull);
      expect(find.text('الصنف المُرجَع'), findsOneWidget);
      expect(find.text('الصنف البديل'), findsOneWidget);
      expect(find.text('ملخّص الاستبدال'), findsOneWidget);
      final dir = Directionality.of(tester.element(find.byType(Scaffold).first));
      expect(dir, TextDirection.rtl);
    });
  }

  testWidgets('الحكم: لا فرق ثم يدفع العميل ثم يُردّ للعميل', (tester) async {
    final draft = await _pump(tester, const Size(1366, 768));
    String verdict() =>
        (tester.widget<Text>(find.byKey(const ValueKey('exchange-verdict'))))
            .data!;
    expect(verdict(), 'لا فرق');

    // مُرجَع بلا فاتورة بسعر 100، بديل بسعر 130 ⇒ يدفع العميل 30.
    await tester.tap(find.byKey(const ValueKey('exchange-mode-no-invoice')));
    await tester.pumpAndSettle();
    await _scan(tester, 'exchange-returned-search', 'BC1');
    await _scan(tester, 'exchange-replacement-search', 'BC2');
    expect(draft.noInvoiceReturned, hasLength(1));
    expect(draft.replacement, hasLength(1));
    expect(verdict(), 'يدفع العميل 30.000');
    expect(find.byKey(const ValueKey('exchange-pay-credit')), findsOneWidget);

    // بديل أرخص ⇒ يُردّ للعميل.
    draft.removeReplacement(draft.replacement.first);
    await tester.pumpAndSettle();
    await _scan(tester, 'exchange-replacement-search', 'BC3');
    expect(verdict(), 'يُردّ للعميل 20.000');
    expect(find.byKey(const ValueKey('exchange-refund-method')), findsOneWidget);
  });

  testWidgets('بفاتورة: بحثٌ ثم اختيارٌ ثم سياجُ الكمية', (tester) async {
    final draft = await _pump(tester, const Size(1366, 768));
    await tester.tap(find.byKey(const ValueKey('exchange-invoice-search-btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('exchange-hit-7')));
    await tester.pumpAndSettle();
    expect(draft.invoiceId, 7);

    await tester.enterText(
        find.byKey(const ValueKey('exchange-return-qty-70')), '1');
    await tester.pumpAndSettle();
    expect(draft.effectiveReturnQty, {70: 1.0});
    expect(draft.summary.returnedValue, closeTo(100, 0.001));

    // أكثر من المباع مرفوضٌ برسالةٍ ولا يدخل المسوّدة.
    await tester.enterText(
        find.byKey(const ValueKey('exchange-return-qty-70')), '5');
    await tester.pumpAndSettle();
    expect(draft.effectiveReturnQty, {70: 1.0});
    expect(find.textContaining('لا يمكن إرجاع أكثر من المتاح'), findsOneWidget);
  });

  testWidgets('بلا فاتورة فوق السقف يُنبَّه إلى اعتماد المسؤول', (tester) async {
    final draft = await _pump(tester, const Size(1366, 768));
    await tester.tap(find.byKey(const ValueKey('exchange-mode-no-invoice')));
    await tester.pumpAndSettle();
    await _scan(tester, 'exchange-returned-search', 'BC1');
    draft.noInvoiceReturned.first.unitPrice = 900;
    draft.touch();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('exchange-approval-note')), findsOneWidget);
  });

  testWidgets('زرّ التأكيد معطّلٌ حتى يكتمل الشقّان', (tester) async {
    final draft = await _pump(tester, const Size(1366, 768));
    FilledButton btn() => tester
        .widget<FilledButton>(find.byKey(const ValueKey('exchange-confirm')));
    expect(btn().onPressed, isNull);
    draft.noInvoice = true;
    draft.addNoInvoiceReturned(_products[0]);
    draft.addReplacement(_products[1]);
    await tester.pumpAndSettle();
    expect(btn().onPressed, isNotNull);
  });
}
