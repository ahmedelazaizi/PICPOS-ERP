// J3 + S4.4 — «عميل نقدي» في شاشة «فاتورة جديدة» (PicPos).
//
// النقديُّ (الافتراضيّ) يختار العميلَ النقديَّ تلقائياً، وخانةُ العميل تصير
// حقلاً نصّيّاً لاسمه (الهاتفُ اختياريّ)؛ «آجل» معطَّلٌ، والمدفوعُ = الصافي،
// ونقصُه يُرفض قبل الحفظ. «حفظ كعميل دائم» ينقل الفاتورةَ إلى العميل الجديد.
// وعميلٌ مسجَّلٌ بلا اسمٍ حرٍّ وبـ«آجل» متاح.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/picpos_invoice_draft.dart';
import 'package:picpos_erp/presentation/invoice_form_picpos/picpos_invoice_form.dart';

typedef _Saved = ({int? party, String method, double paid, double net});
typedef _Pumped = ({
  List<_Saved> saved,
  List<({String? name, String? phone})> oneTime,
  List<String> created,
});

void main() {
  const parties = [
    PicPosPartyOption(id: 1, name: 'عميل نقدي', isCashParty: true),
    PicPosPartyOption(id: 5, name: 'شركة النيل'),
  ];

  Future<
      ({
        List<_Saved> saved,
        List<({String? name, String? phone})> oneTime,
        List<String> created,
      })> pump(
    WidgetTester tester, {
    List<PicPosPartyOption> list = parties,
  }) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final saved = <_Saved>[];
    final oneTime = <({String? name, String? phone})>[];
    final created = <String>[];
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: Scaffold(
        body: PicPosInvoiceForm(
          kind: PicPosInvoiceKind.sales,
          parties: list,
          products: const [
            PicPosProductOption(id: 1, name: 'صنف تجريبي', salePrice: 10, costPrice: 6),
          ],
          warehouses: const [PicPosWarehouseOption(id: 2, name: 'المخزن')],
          costCenters: const [],
          systemTaxRate: 0,
          invoiceNumberPreview: 'INV-1',
          initialWarehouseId: 2,
          onCancel: () {},
          onOneTimeCustomerChanged: oneTime.add,
          onSaveAsPermanentCustomer: (context, {required name, phone}) async {
            created.add('$name|$phone');
            return PicPosPartyOption(id: 99, name: name);
          },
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
              saved.add((party: partyId, method: paymentMethod, paid: paid, net: net)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return (saved: saved, oneTime: oneTime, created: created);
  }

  const nameKey = Key('picpos_one_time_name');
  const searchKey = Key('picpos_party_search_field');

  /// من حقل الاسم النقديّ إلى بحث عميلٍ مسجَّل ثم اختيار [id].
  Future<void> switchToRegistered(WidgetTester tester, String text, int id) async {
    await tester.tap(find.byKey(const Key('picpos_use_registered_customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(searchKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(searchKey), text);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('picpos_party_option_$id')));
    await tester.pumpAndSettle();
  }

  Future<void> addLine(WidgetTester tester) async {
    await tester.enterText(find.byKey(quickAddSearchKey), 'صنف تجريبي');
    await tester.tap(find.text('إضافة'));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('مراجعة واعتماد'));
    await tester.pumpAndSettle();
  }

  testWidgets('cash by default: the cash customer is selected and the customer '
      'cell is a text field for its name', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('picpos_cash_customer_block')), findsOneWidget);
    expect(find.byKey(nameKey), findsOneWidget);
    expect(find.byKey(searchKey), findsNothing,
        reason: 'no registered-customer search while on the cash customer');
    expect(find.byKey(const Key('picpos_one_time_customer')), findsOneWidget);
  });

  testWidgets('cash customer: credit is disabled and paid = net', (tester) async {
    final r = await pump(tester);
    await addLine(tester);
    final credit = find.byKey(const ValueKey('picpos_method_credit'));
    expect(tester.widget<InkWell>(credit).onTap, isNull);
    expect(tester.widget<InkWell>(find.byKey(const ValueKey('picpos_method_transfer'))).onTap,
        isNotNull,
        reason: 'a transfer is a full payment');
    await tester.tap(credit, warnIfMissed: false);
    await tester.pumpAndSettle();
    // المرحلة ٢ (قرارُ المالك): حقلُ «المدفوع» في الشريط السفليّ للعميل المسجَّل
    // فقط — فالعميلُ النقديّ لا حقلَ له، ويُحفَظ مدفوعُه = الصافي تلقائياً.
    expect(find.byKey(const Key('picpos_paid_field')), findsNothing);
    await save(tester);
    expect(r.saved.single, (party: 1, method: 'cash', paid: 10.0, net: 10.0));
  });

  testWidgets(
      'cash customer: no paid field, so a short payment cannot even be typed '
      '(it always saves paid = net)', (tester) async {
    // كان هذا الاختبارُ «يُدخل ٣ ويُرفَض الحفظ». بعد نقل المدفوع إلى الشريط
    // السفليّ للمسجَّلين فقط، النقصُ على النقديّ غيرُ قابلٍ للإدخال أصلاً؛
    // وحارسُ `_cashShortPaymentReason` يبقى دفاعاً (وحدُّه مقيسٌ في
    // `picPosPaidInFull` أدناه).
    final r = await pump(tester);
    await addLine(tester);
    expect(find.byKey(const Key('picpos_paid_field')), findsNothing);
    await save(tester);
    expect(r.saved.single, (party: 1, method: 'cash', paid: 10.0, net: 10.0));
  });

  testWidgets('cash customer: the typed name/phone reach the save, no account',
      (tester) async {
    final r = await pump(tester);
    await tester.enterText(find.byKey(nameKey), ' سليمان ');
    await tester.enterText(find.byKey(const Key('picpos_one_time_phone')), '0791234567');
    await addLine(tester);
    await save(tester);
    expect(r.saved.single.party, 1);
    expect(r.oneTime.single, (name: 'سليمان', phone: '0791234567'));
    expect(r.created, isEmpty, reason: 'nothing creates a party implicitly');
  });

  testWidgets('the phone and the name are optional', (tester) async {
    final r = await pump(tester);
    await addLine(tester);
    await save(tester);
    expect(r.saved.single.party, 1);
    expect(r.oneTime.single, (name: null, phone: null));
  });

  testWidgets('«حفظ كعميل دائم» switches the invoice to the new customer', (tester) async {
    final r = await pump(tester);
    final button = find.byKey(const Key('picpos_save_permanent_customer'));
    expect(tester.widget<OutlinedButton>(button).onPressed, isNull,
        reason: 'needs a typed name first');
    await tester.enterText(find.byKey(nameKey), 'محل الوادي');
    await tester.pump();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(r.created, ['محل الوادي|null']);
    expect(find.byKey(const Key('picpos_one_time_customer')), findsNothing,
        reason: 'the invoice is no longer on the cash customer');
    expect(find.byKey(searchKey), findsOneWidget);
    await addLine(tester);
    await save(tester);
    expect(r.saved.single.party, 99);
    expect(r.oneTime.single, (name: null, phone: null));
  });

  testWidgets('a registered customer: no name, credit available', (tester) async {
    final r = await pump(tester);
    await switchToRegistered(tester, 'النيل', 5);
    expect(find.byKey(const Key('picpos_one_time_customer')), findsNothing);
    expect(find.byKey(nameKey), findsNothing);
    await addLine(tester);
    final credit = find.byKey(const ValueKey('picpos_method_credit'));
    expect(tester.widget<InkWell>(credit).onTap, isNotNull);
    await tester.tap(credit);
    await tester.pumpAndSettle();
    await save(tester);
    expect(r.saved.single, (party: 5, method: 'credit', paid: 0.0, net: 10.0));
    expect(r.oneTime.single, (name: null, phone: null));
  });

  testWidgets('credit chosen first, then the cash customer: back to cash and paid',
      (tester) async {
    final r = await pump(tester);
    await switchToRegistered(tester, 'النيل', 5);
    await addLine(tester);
    await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(searchKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(searchKey), 'نقدي');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('picpos_party_option_1')));
    await tester.pumpAndSettle();
    expect(find.byKey(nameKey), findsOneWidget);
    await save(tester);
    expect(r.saved.single, (party: 1, method: 'cash', paid: 10.0, net: 10.0));
  });

  // ── (م‑1/م‑2) دفعٌ أقلّ من الصافي لعميلٍ مسجَّل بطريقة نقدي/تحويل ──────────
  const paidKey = Key('picpos_paid_field');
  const confirmKey = Key('picpos_partial_confirm');
  const confirmOk = Key('picpos_partial_confirm_ok');
  const confirmCancel = Key('picpos_partial_confirm_cancel');

  Future<_Pumped> registeredWithLine(WidgetTester tester) async {
    final r = await pump(tester);
    await switchToRegistered(tester, 'النيل', 5);
    await addLine(tester);
    return r;
  }

  testWidgets('registered customer, cash, partial 3 of 10: saved only after an '
      'explicit confirmation naming the 7.000 left on account', (tester) async {
    final r = await registeredWithLine(tester);
    await tester.enterText(find.byKey(paidKey), '3');
    await save(tester);
    expect(find.byKey(confirmKey), findsOneWidget);
    expect(find.textContaining('7.000'), findsWidgets);
    expect(r.saved, isEmpty, reason: 'nothing is saved before the confirmation');
    await tester.tap(find.byKey(confirmOk));
    await tester.pumpAndSettle();
    expect(r.saved.single, (party: 5, method: 'cash', paid: 3.0, net: 10.0));
  });

  testWidgets('registered customer, cash, partial: cancelling saves nothing',
      (tester) async {
    final r = await registeredWithLine(tester);
    await tester.enterText(find.byKey(paidKey), '3');
    await save(tester);
    await tester.tap(find.byKey(confirmCancel));
    await tester.pumpAndSettle();
    expect(r.saved, isEmpty);
    expect(find.byKey(confirmKey), findsNothing);
  });

  testWidgets('registered customer, cash: a cleared paid field is not saved as '
      'zero silently', (tester) async {
    final r = await registeredWithLine(tester);
    await tester.enterText(find.byKey(paidKey), '');
    await save(tester);
    expect(find.byKey(confirmKey), findsOneWidget);
    expect(find.textContaining('10.000'), findsWidgets);
    expect(r.saved, isEmpty);
  });

  testWidgets('registered customer, cash: non-numeric paid text asks first',
      (tester) async {
    final r = await registeredWithLine(tester);
    await tester.enterText(find.byKey(paidKey), 'abc');
    await save(tester);
    expect(find.byKey(confirmKey), findsOneWidget);
    expect(r.saved, isEmpty);
  });

  testWidgets('registered customer, transfer, partial: confirmation too',
      (tester) async {
    final r = await registeredWithLine(tester);
    await tester.tap(find.byKey(const ValueKey('picpos_method_transfer')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(paidKey), '4');
    await save(tester);
    expect(find.byKey(confirmKey), findsOneWidget);
    await tester.tap(find.byKey(confirmOk));
    await tester.pumpAndSettle();
    expect(r.saved.single, (party: 5, method: 'transfer', paid: 4.0, net: 10.0));
  });

  testWidgets('registered customer, cash, fully paid: no confirmation',
      (tester) async {
    final r = await registeredWithLine(tester);
    await save(tester);
    expect(find.byKey(confirmKey), findsNothing);
    expect(r.saved.single, (party: 5, method: 'cash', paid: 10.0, net: 10.0));
  });

  testWidgets('registered customer, deliberate credit (even with a part paid): '
      'no confirmation', (tester) async {
    final r = await registeredWithLine(tester);
    await tester.tap(find.byKey(const ValueKey('picpos_method_credit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(paidKey), '3');
    await save(tester);
    expect(find.byKey(confirmKey), findsNothing);
    expect(r.saved.single, (party: 5, method: 'credit', paid: 3.0, net: 10.0));
  });

  testWidgets('registered customer, cash: a first keystroke is honoured (paid 3)',
      (tester) async {
    final r = await registeredWithLine(tester);
    await tester.enterText(find.byKey(paidKey), '3');
    await tester.pump();
    final paid = tester.widget<TextField>(find.byKey(paidKey));
    expect(paid.controller!.text, '3');
    expect(r.saved, isEmpty);
  });

  testWidgets('cash customer + transfer: still no paid field, saves paid = net',
      (tester) async {
    // (المرحلة ٢) كان: «تحويل + مبلغٌ ناقص يُرفَض». الآن لا حقلَ مدفوعٍ للنقديّ
    // بأيّ طريقة، فالتحويلُ يُسدَّد كاملاً.
    final r = await pump(tester);
    await addLine(tester);
    await tester.tap(find.byKey(const ValueKey('picpos_method_transfer')));
    await tester.pumpAndSettle();
    expect(find.byKey(paidKey), findsNothing);
    await save(tester);
    expect(r.saved.single,
        (party: 1, method: 'transfer', paid: 10.0, net: 10.0));
  });

  testWidgets('a typed free name is not sent once a registered customer is '
      'chosen', (tester) async {
    final r = await pump(tester);
    await tester.enterText(find.byKey(nameKey), 'سليمان');
    await tester.enterText(find.byKey(const Key('picpos_one_time_phone')), '0791');
    await tester.pump();
    await switchToRegistered(tester, 'النيل', 5);
    await addLine(tester);
    await save(tester);
    expect(r.saved.single.party, 5);
    expect(r.oneTime.single, (name: null, phone: null));
  });

  // ── (م‑3) تسامحُ النقص: 0.01 = ١٠ فلسات (قاعدةُ النظام) بثلاث خانات ────────
  // (المرحلة ٢) كانت ستّ حالاتٍ تُكتَب في حقل مدفوع العميل النقديّ؛ وقد زال
  // الحقلُ للنقديّ، فالحدُّ يُقاس على الدالّة نفسِها (`picPosPaidInFull` أدناه)
  // التي يقرؤها الحارسُ.
  test('picPosPaidInFull: boundary shortfalls 0.000 / 0.009 / 0.010 / 0.011', () {
    // الحدُّ واحدٌ: kSettlementEpsilon (0.01) وهو نفسُ kUnpaidEpsilon للحارس.
    final t = PicPosInvoiceTotals.from(const [
      PicPosInvoiceLine(
          productId: 1, productName: 'x', quantity: 1, unitPrice: 10, taxRate: 0),
    ], kind: PicPosInvoiceKind.sales);
    expect(t.net, 10);
    expect(picPosPaidInFull(t, 10.0), isTrue); // 0.000
    expect(picPosPaidInFull(t, 9.991), isTrue); // 0.009
    expect(picPosPaidInFull(t, 9.990), isTrue); // 0.010
    expect(picPosPaidInFull(t, 9.989), isFalse); // 0.011
    expect(picPosPaidInFull(t, 0), isFalse);
  });

  testWidgets('without a cash customer in the list nothing is preselected',
      (tester) async {
    final r = await pump(tester, list: const [PicPosPartyOption(id: 5, name: 'شركة النيل')]);
    expect(find.byKey(nameKey), findsNothing);
    expect(find.byKey(searchKey), findsOneWidget);
    await addLine(tester);
    await save(tester);
    expect(r.saved, isEmpty, reason: 'a customer is still required');
  });
}
