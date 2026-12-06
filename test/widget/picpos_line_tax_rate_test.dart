// نسبةُ الضريبة على سطر الفاتورة الحيّة + زرُّ «صنف جديد» في المشتريات.
//
// المقيس: الاختيارُ بالنقر المطوَّل (والنقرُ العاديُّ يبقى تبديلَ التفعيل)،
// وصولُ النسبة المختارة إلى نداء الحفظ، غيابُ الصلاحية ⇒ لا تغيير، رفضُ نسبةٍ
// خارج السلّم، وإدراجُ الصنف الجديد سطراً بنسبته.
import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/tax/line_tax_rate_override.dart';
import 'package:picpos_erp/core/tax/tax_rate_policy.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

void main() {
  const products = [
    PicPosProductOption(
      id: 1,
      name: 'صنف تجريبي',
      salePrice: 100,
      costPrice: 100,
      taxRate: 16,
    ),
    PicPosProductOption(
      id: 2,
      name: 'صنف معفى',
      salePrice: 50,
      costPrice: 50,
      taxExempt: true,
    ),
  ];
  const parties = [PicPosPartyOption(id: 5, name: 'شركة النيل', meta: 'آجل')];
  const warehouses = [PicPosWarehouseOption(id: 2, name: 'المخزن الرئيسي')];

  tearDown(TaxRatePolicy.resetForTests);

  Future<List<Map<String, dynamic>>> pump(
    WidgetTester tester, {
    required PicPosInvoiceKind kind,
    bool? editable = true,
    bool costEditable = false,
    PicPosInvoiceInitial? initial,
    Future<PicPosProductOption?> Function(BuildContext)? onCreateProduct,
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final saves = <Map<String, dynamic>>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: PicPosInvoiceForm(
          kind: kind,
          lineTaxRateEditable: editable,
          purchaseCostEditable: costEditable,
          onCreateProduct: onCreateProduct,
          parties: parties,
          products: products,
          warehouses: warehouses,
          costCenters: const [],
          systemTaxRate: 16,
          invoiceNumberPreview: 'INV-1',
          initialWarehouseId: 2,
          initial: initial,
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
          }) async {
            saves.add({'items': items, 'tax': tax, 'net': net});
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return saves;
  }

  Future<void> pickParty(WidgetTester tester, PicPosInvoiceKind kind) async {
    await tester.tap(find.text(kind.isSales ? 'اختر العميل' : 'اختر المورد'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('شركة النيل'));
    await tester.pumpAndSettle();
  }

  Future<void> addProduct(WidgetTester tester, String name) async {
    await tester.enterText(find.byKey(quickAddSearchKey), name);
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();
  }

  /// يفتح اختيارَ النسبة بالنقر المطوَّل على حبّة السطر.
  Future<void> longPressPill(WidgetTester tester, String shown) async {
    await tester.longPress(find.text(shown).first);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('تطبيق'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    final edit = find.text('حفظ التعديلات');
    await tester.tap(edit.evaluate().isNotEmpty ? edit : find.text('مراجعة واعتماد'));
    await tester.pump();
  }

  Map<String, dynamic> theItem(List<Map<String, dynamic>> saves) =>
      (saves.single['items'] as List<Map<String, dynamic>>).single;

  for (final kind in PicPosInvoiceKind.values) {
    final tag = kind.isSales ? 'مبيعات' : 'مشتريات';

    testWidgets('$tag: النقرُ المطوَّل يختار النسبةَ فتصل الحفظَ وتتغيّر الضريبة',
        (tester) async {
      final saves = await pump(tester, kind: kind);
      await pickParty(tester, kind);
      await addProduct(tester, 'صنف تجريبي');
      expect(find.text('16%'), findsWidgets);

      await longPressPill(tester, '16%');
      // السلّمُ كلُّه من TaxRatePolicy.
      for (final r in TaxRatePolicy.activeRates.where((r) => r > 0)) {
        expect(find.text('${r.toStringAsFixed(0)}%'), findsWidgets);
      }
      await choose(tester, '4%');
      expect(find.text('4%'), findsWidgets, reason: 'الحبّةُ تعرض النسبةَ الجديدة');

      await save(tester);
      expect(saves, hasLength(1));
      final it = theItem(saves);
      expect(it['taxRate'], 4);
      expect(it['taxEnabled'], isTrue);
      expect(it['taxAmount'], closeTo(4.0, 0.0005), reason: '100 × 4%');
      expect(saves.single['tax'], closeTo(4.0, 0.0005));
      expect(saves.single['net'], closeTo(104.0, 0.0005));
      expect(it[kProductTaxRateKey], 16,
          reason: 'نسبةُ الصنف وقتَ الحفظ — يقرؤها التدقيق');
    });

    testWidgets('$tag: اختيارُ «بلا ضريبة» يُطفئ السطرَ (معفىً) ويصل صفراً',
        (tester) async {
      final saves = await pump(tester, kind: kind);
      await pickParty(tester, kind);
      await addProduct(tester, 'صنف تجريبي');
      await longPressPill(tester, '16%');
      await choose(tester, 'بلا ضريبة (0%)');
      await save(tester);
      final it = theItem(saves);
      expect(it['taxRate'], 0);
      expect(it['taxEnabled'], isFalse);
      expect(it['taxAmount'], 0);
      expect(saves.single['tax'], 0);
    });

    testWidgets('$tag: لا صلاحية ⇒ تُرى النسبةُ ولا تتغيّر', (tester) async {
      final saves = await pump(tester, kind: kind, editable: false);
      await pickParty(tester, kind);
      await addProduct(tester, 'صنف تجريبي');
      await longPressPill(tester, '16%');
      expect(find.text('تطبيق'), findsNothing, reason: 'لا منتقيَ بلا صلاحية');
      expect(find.text('4%'), findsNothing);
      expect(find.text('16%'), findsWidgets);
      await save(tester);
      final it = theItem(saves);
      expect(it['taxRate'], 16);
      expect(it.containsKey(kProductTaxRateKey), isFalse);
    });

    testWidgets('$tag: النقرُ العاديُّ يبقى تبديلَ التفعيل', (tester) async {
      final saves = await pump(tester, kind: kind);
      await pickParty(tester, kind);
      await addProduct(tester, 'صنف تجريبي');
      await tester.tap(find.text('16%'));
      await tester.pumpAndSettle();
      expect(find.text('بلا'), findsWidgets);
      expect(find.text('تطبيق'), findsNothing, reason: 'النقرُ لا يفتح المنتقي');
      await save(tester);
      expect(theItem(saves)['taxEnabled'], isFalse);
    });

    testWidgets('$tag: صنفٌ معفى لا تُعدَّل نسبتُه على السطر', (tester) async {
      await pump(tester, kind: kind);
      await addProduct(tester, 'صنف معفى');
      await longPressPill(tester, 'بلا');
      expect(find.text('تطبيق'), findsNothing);
    });

    testWidgets('$tag: انحدار — بلا تعديل لا مفتاحَ جديدَ والنسبةُ كما كانت',
        (tester) async {
      final saves = await pump(tester, kind: kind);
      await pickParty(tester, kind);
      await addProduct(tester, 'صنف تجريبي');
      await save(tester);
      final it = theItem(saves);
      expect(it['taxRate'], 16);
      expect(it['taxAmount'], closeTo(16.0, 0.0005));
      expect(it.containsKey(kProductTaxRateKey), isFalse);
    });
  }

  testWidgets('سطرٌ مخزَّنٌ بنسبةٍ خارج السلّم لا يُحجَب (لم يخترها المستخدم)، '
      'والمخالفةُ الحرّةُ تُرفَض عند الحفظ', (tester) async {
    final saves = await pump(
      tester,
      kind: PicPosInvoiceKind.sales,
      initial: const PicPosInvoiceInitial(
        partyId: 5,
        paymentMethod: 'credit',
        lines: [
          PicPosInvoiceLine(
              productId: 1,
              productName: 'صنف تجريبي',
              quantity: 1,
              unitPrice: 100,
              taxRate: 7, // ليست في السلّم الافتراضيّ ولا تخصّ الصنف (16)
              taxEnabled: true),
        ],
      ),
    );
    // سطرٌ مخزَّنٌ على فاتورةٍ مفتوحةٍ لا يُتَّهَم (النسبةُ نفسُها المخزَّنة).
    await save(tester);
    expect(saves, hasLength(1));
    expect(() => assertLineTaxRatesAllowed([
          {
            'productId': 1,
            'productName': 'x',
            'taxRate': 7.0,
            'taxEnabled': true,
            kProductTaxRateKey: 16.0,
          }
        ]), throwsArgumentError);
  });

  testWidgets('السلّمُ المضبوطُ هو ما يُعرَض — لا نسبةَ حرّة', (tester) async {
    TaxRatePolicy.configureFromSetting('0,5');
    await pump(tester, kind: PicPosInvoiceKind.sales);
    await pickParty(tester, PicPosInvoiceKind.sales);
    await addProduct(tester, 'صنف تجريبي');
    await longPressPill(tester, '16%');
    expect(find.text('5%'), findsOneWidget);
    expect(find.text('4%'), findsNothing);
    expect(find.text('بلا ضريبة (0%)'), findsOneWidget);
  });

  testWidgets('فاتورةٌ مفتوحةٌ للتعديل: نسبةُ السطر المخزَّنة تُحفَظ لا نسبةُ الصنف',
      (tester) async {
    final saves = await pump(
      tester,
      kind: PicPosInvoiceKind.purchase,
      initial: const PicPosInvoiceInitial(
        partyId: 5,
        paymentMethod: 'credit',
        lines: [
          PicPosInvoiceLine(
              productId: 1,
              productName: 'صنف تجريبي',
              quantity: 1,
              unitPrice: 100,
              taxRate: 4,
              taxEnabled: true),
        ],
      ),
    );
    expect(find.text('4%'), findsWidgets);
    await save(tester);
    final it = theItem(saves);
    expect(it['taxRate'], 4);
    expect(it.containsKey(kProductTaxRateKey), isFalse,
        reason: 'لم يُلمَس السطر: لا تُتَّهَم الفاتورةُ القديمة بمخالفةٍ جديدة');
  });

  group('الصلاحيّةُ الافتراضيّةُ بالنمط (المنادي لم يمرّر شيئاً)', () {
    Future<void> openPicker(WidgetTester tester, PicPosInvoiceKind kind,
        {required bool costEditable}) async {
      await pump(tester,
          kind: kind, editable: null, costEditable: costEditable);
      await pickParty(tester, kind);
      await addProduct(tester, 'صنف تجريبي');
      await longPressPill(tester, '16%');
    }

    testWidgets('المبيعات: بلا تمريرٍ من المنادي لا تُفتح القائمة', (tester) async {
      await openPicker(tester, PicPosInvoiceKind.sales, costEditable: true);
      expect(find.text('تطبيق'), findsNothing,
          reason: 'المبيعاتُ لا ترث purchases_cost_edit');
    });

    testWidgets('المبيعات: النقرُ المطوَّل والزرُّ الأيمنُ بلا صلاحيةٍ لا يفتحان',
        (tester) async {
      await pump(tester, kind: PicPosInvoiceKind.sales, editable: false);
      await pickParty(tester, PicPosInvoiceKind.sales);
      await addProduct(tester, 'صنف تجريبي');
      await tester.tap(find.text('16%').first, buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      expect(find.text('تطبيق'), findsNothing);
      await longPressPill(tester, '16%');
      expect(find.text('تطبيق'), findsNothing);
    });

    testWidgets('المبيعات: بالصلاحيّة (pos_price_edit عبر المنادي) تُفتح القائمة',
        (tester) async {
      await pump(tester, kind: PicPosInvoiceKind.sales, editable: true);
      await pickParty(tester, PicPosInvoiceKind.sales);
      await addProduct(tester, 'صنف تجريبي');
      await longPressPill(tester, '16%');
      expect(find.text('تطبيق'), findsOneWidget);
    });

    testWidgets('المشتريات: تتبع purchases_cost_edit — بها تُفتح وبلاها لا',
        (tester) async {
      await openPicker(tester, PicPosInvoiceKind.purchase, costEditable: true);
      expect(find.text('تطبيق'), findsOneWidget);
    });

    testWidgets('المشتريات: بلا purchases_cost_edit لا تُفتح', (tester) async {
      await openPicker(tester, PicPosInvoiceKind.purchase, costEditable: false);
      expect(find.text('تطبيق'), findsNothing);
    });
  });

  group('زرُّ «صنف جديد»', () {    const created = PicPosProductOption(
      id: 9,
      name: 'صنف جديد من الفاتورة',
      salePrice: 20,
      costPrice: 10,
      taxRate: 4,
    );

    testWidgets('المشتريات: يُدرج السطرَ بنسبته ولا يُعدّ مخالفة', (tester) async {
      var calls = 0;
      final saves = await pump(
        tester,
        kind: PicPosInvoiceKind.purchase,
        onCreateProduct: (_) async {
          calls++;
          return created;
        },
      );
      await pickParty(tester, PicPosInvoiceKind.purchase);
      await tester.tap(find.byKey(const Key('picpos_new_product_button')));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('صنف جديد من الفاتورة'), findsWidgets);
      expect(find.text('4%'), findsWidgets);
      await save(tester);
      final it = theItem(saves);
      expect(it['productId'], 9);
      expect(it['taxRate'], 4);
      expect(it['taxAmount'], closeTo(0.4, 0.0005), reason: '10 × 4%');
      expect(it.containsKey(kProductTaxRateKey), isFalse,
          reason: 'نسبةُ صنفٍ جديدٍ من الفاتورة ليست مخالفة');
    });

    testWidgets('إلغاءُ الحوار لا يُدرج شيئاً', (tester) async {
      await pump(tester,
          kind: PicPosInvoiceKind.purchase, onCreateProduct: (_) async => null);
      await tester.tap(find.byKey(const Key('picpos_new_product_button')));
      await tester.pumpAndSettle();
      expect(find.text('صنف جديد من الفاتورة'), findsNothing);
    });

    testWidgets('لا يظهر في المبيعات ولو مُرِّر الرابط', (tester) async {
      await pump(tester,
          kind: PicPosInvoiceKind.sales, onCreateProduct: (_) async => created);
      expect(find.byKey(const Key('picpos_new_product_button')), findsNothing);
    });

    testWidgets('لا يظهر في المشتريات بلا رابط', (tester) async {
      await pump(tester, kind: PicPosInvoiceKind.purchase);
      expect(find.byKey(const Key('picpos_new_product_button')), findsNothing);
    });
  });
}
