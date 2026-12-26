// CASH-1 (قرار المالك 26-12): «البيع بلا عميل هو عميل نقدي، والعميل النقدي نقدي
// دائماً ولا يوجد نقص عليه أبداً».
//
// كلُّ مدخلٍ محلّيّ يُختبر بالخدمة التي تناديها الشاشة: نقصٌ بفلسٍ واحد فأكثر
// يُرفض برسالة واضحة ولا يترك أيَّ أثر (لا فاتورة ولا قيد ولا حركة خزنة أو مخزون
// ولا رصيد)، والسدادُ الكاملُ يُقبل بلا باقٍ.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/providers/providers.dart'
    show salesRepositoryProvider;
import 'package:picpos_erp/data/repositories/sale_credit_party_guard.dart';

import '../scenarios/scenario_world.dart';

const _ownerText =
    'البيع النقدي يتطلب دفع كامل المبلغ؛ اختر عميلاً للبيع الآجل';

class _ClientMode extends Fake implements SyncInterceptor {
  @override
  bool get isClientModeImpl => true;
  @override
  bool get isMirrorModeImpl => false;
}

void main() {
  late ScenarioWorld w;
  late int cashId;
  late int bankSafeId;
  late int clickSafeId;
  late int product;

  const price = 12.343;

  setUp(() async {
    SyncInterceptor.instance = null;
    w = await ScenarioWorld.create();
    cashId = (await w.db.systemPartyId(kSystemRoleCashCustomer))!;
    bankSafeId = (await w.db.getDefaultSafeByType('bank'))!.id;
    clickSafeId = (await w.db.getDefaultSafeByType('click'))?.id ?? bankSafeId;
    product = await w.addProduct('C1', price: price, cost: 5, stock: 100);
  });
  tearDown(() async {
    SyncInterceptor.instance = null;
    await w.dispose();
  });

  /// بصمةُ كلِّ ما قد يتركه بيعٌ مرفوض.
  Future<String> footprint() async {
    final row = await w.db.customSelect('SELECT '
        '(SELECT COUNT(*) FROM sales_invoices) AS inv, '
        '(SELECT COALESCE(SUM(total * 1000 + paid), 0) FROM sales_invoices) AS sums, '
        '(SELECT COUNT(*) FROM sales_invoice_items) AS items, '
        '(SELECT COUNT(*) FROM journal_entries) AS je, '
        '(SELECT COUNT(*) FROM safe_transactions) AS st, '
        '(SELECT COUNT(*) FROM stock_movements) AS sm, '
        '(SELECT COALESCE(SUM(balance), 0) FROM safes) AS safes, '
        '(SELECT COALESCE(SUM(balance), 0) FROM parties) AS parties, '
        '(SELECT COUNT(*) FROM parties) AS party_count, '
        '(SELECT COUNT(*) FROM sync_outbox) AS outbox').getSingle();
    return row.data.toString();
  }

  /// لا باقيَ على فاتورةٍ نقديّة، ولا رصيدَ على «عميل نقدي».
  Future<void> expectCashCustomerClean() async {
    expect(await w.db.getCashCustomerShortfalls(), isEmpty);
    expect(FinancialUtils.toMinorUnits(await w.partyBalance(cashId)), 0);
    expect(await w.unbalancedEntries(), isEmpty);
  }

  SaleRequest request({
    required double paid,
    double unitPrice = price,
    String method = 'cash',
    double? cash,
    double? bank,
    double? click,
    int? customerId,
    String? adhoc,
    String? deliveryStatus,
    double loyalty = 0,
    String saleType = 'default',
  }) =>
      SaleRequest(
        items: [w.line(product, 1, unitPrice)],
        customerId: customerId,
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: method,
        paidAmount: paid,
        cashAmount: cash,
        bankAmount: bank,
        clickAmount: click,
        cashSafeId: w.cashSafeId,
        bankSafeId: bankSafeId,
        clickSafeId: clickSafeId,
        adhocCustomerName: adhoc,
        deliveryStatus: deliveryStatus,
        loyaltyRedeemValue: loyalty,
        saleType: saleType,
        taxEnabled: false,
      );

  Future<void> expectRejected(SaleRequest r) async {
    final before = await footprint();
    final result = await w.sales.completeSalesTransaction(r);
    expect(result.isSuccess, isFalse, reason: 'بيعٌ نقديٌّ ناقصٌ حُفظ');
    expect(isCustomerRequiredForCredit(result.errorMessage), isTrue,
        reason: result.errorMessage);
    expect(saleRejectionText(result.errorMessage!), _ownerText);
    expect(await footprint(), before, reason: 'الرفضُ ترك أثراً');
  }

  group('البيع السريع والفاتورة والطاولات: نقصٌ بأيّ طريقة دفع يُرفض', () {
    final shortfalls = <String, SaleRequest Function(int?, String?)>{
      'نقد ناقص 3 فلوس': (c, n) =>
          request(paid: 12.34, cash: 12.34, customerId: c, adhoc: n),
      'نقد ناقص فلساً واحداً': (c, n) =>
          request(paid: 12.342, cash: 12.342, customerId: c, adhoc: n),
      'مقسّم 6.17 + 6.17': (c, n) => request(
          paid: 12.34, method: 'multiple', cash: 6.17, bank: 6.17,
          customerId: c, adhoc: n),
      'مقسّم ثلاثي ناقص فلساً': (c, n) => request(
          paid: 12.342, method: 'mixed', cash: 4, bank: 4, click: 4.342,
          customerId: c, adhoc: n),
      'بطاقة': (c, n) => request(
          paid: 12.34, method: 'card', bank: 12.34, customerId: c, adhoc: n),
      'تحويل': (c, n) => request(
          paid: 12.34, method: 'transfer', bank: 12.34, customerId: c, adhoc: n),
      'كليك': (c, n) => request(
          paid: 12.34, method: 'click', click: 12.34, customerId: c, adhoc: n),
      'آجل بلا دفع': (c, n) =>
          request(paid: 0, method: 'credit', customerId: c, adhoc: n),
      'آجل بدفعة تنقص فلوساً': (c, n) =>
          request(paid: 12.34, method: 'credit', customerId: c, adhoc: n),
      'فاتورة طاولة': (c, n) => request(
          paid: 12.34, cash: 12.34, customerId: c, adhoc: n, saleType: 'table'),
      'توصيل غير مسلَّم': (c, n) => request(
          paid: 12.34, cash: 12.34, customerId: c, adhoc: n,
          deliveryStatus: 'pending'),
    };
    shortfalls.forEach((name, build) {
      test('$name: بلا عميل، وعلى «عميل نقدي»، وباسمٍ حر', () async {
        await expectRejected(build(null, null));
        await expectRejected(build(cashId, null));
        await expectRejected(build(null, 'زبون عابر'));
      });
    });

    test('99.99 من 100 (كان يُحفظ pending) يُرفض', () async {
      await expectRejected(request(unitPrice: 100, paid: 99.99, cash: 99.99));
    });

    test('السداد الكامل يُقبل بلا باقٍ ولا رصيد، بكل صيغة طرف', () async {
      for (final (c, n) in [(null, null), (cashId, null), (null, 'زبون عابر')]) {
        final r = await w.sales.completeSalesTransaction(
            request(paid: price, cash: price, customerId: c, adhoc: n));
        expect(r.isSuccess, isTrue, reason: r.errorMessage);
        final inv = (await w.db.getSalesInvoiceById(r.invoiceId!))!;
        expect(inv.status, 'completed');
        expect(inv.paid, price);
      }
      final mixed = await w.sales.completeSalesTransaction(request(
          paid: price, method: 'multiple', cash: 6.17, bank: 6.173));
      expect(mixed.isSuccess, isTrue, reason: mixed.errorMessage);
      await expectCashCustomerClean();
    });

    test('العميل المسجَّل: الدفع الجزئي يبقى مسموحاً', () async {
      final c = await w.addCustomer('مسجَّل');
      final r = await w.sales.completeSalesTransaction(
          request(paid: 12.34, cash: 12.34, customerId: c));
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
      expect(FinancialUtils.toMinorUnits(await w.partyBalance(c)), 3);
    });

    test('وضع العميل: الرفض قبل الإرسال والحفظ المحلي والطابور', () async {
      SyncInterceptor.instance = _ClientMode();
      await expectRejected(request(paid: 12.34, cash: 12.34));
    });
  });

  group('تقريب النقد المشروع (pos_total_rounding)', () {
    test('المقرَّب مقبول وبلا باقٍ، وما دونه بفلس يُرفض', () async {
      await w.db.setSetting('pos_total_rounding', '1'); // خطوة 0.05
      final ok = await w.sales.completeSalesTransaction(
          request(unitPrice: 114.07, paid: 114.05, cash: 114.05));
      expect(ok.isSuccess, isTrue, reason: ok.errorMessage);
      final inv = (await w.db.getSalesInvoiceById(ok.invoiceId!))!;
      expect(inv.roundingAdjustment, closeTo(0.02, 1e-9));
      await expectCashCustomerClean();

      await expectRejected(
          request(unitPrice: 114.07, paid: 114.049, cash: 114.049));
    });

    test('البطاقة والتوصيل المؤجَّل لا يُقرَّبان: نقصهما ليس تقريباً', () async {
      await w.db.setSetting('pos_total_rounding', '1');
      await expectRejected(request(
          unitPrice: 114.07, paid: 114.05, method: 'card', bank: 114.05));
      await expectRejected(request(
          unitPrice: 114.07, paid: 114.05, cash: 114.05,
          deliveryStatus: 'pending'));
    });

    test('بلا سياسة مفعّلة لا تقريب: يُرفض', () async {
      await expectRejected(
          request(unitPrice: 114.07, paid: 114.05, cash: 114.05));
    });
  });

  test('خصم نقاط الولاء لا يُغطّي نقصاً على العميل النقدي', () async {
    final before = await footprint();
    final r = await w.sales.completeSalesTransaction(
        request(paid: price - 1, cash: price - 1, loyalty: 1));
    expect(r.isSuccess, isFalse);
    expect(await footprint(), before);
  });

  test('الـDAO (خطّ الدفاع الأخير): بلا عميل بنقص فلس يُرفض بلا أثر', () async {
    Future<int> direct({required double paid, int? customer, String type = 'default'}) =>
        w.db.createSalesInvoice(
          customerId: customer,
          warehouseId: w.warehouseId,
          userId: w.userId,
          subtotal: price,
          discount: 0,
          tax: 0,
          total: price,
          paid: paid,
          paymentMethod: paid == 0 ? 'credit' : 'cash',
          cashSafeId: w.cashSafeId,
          saleType: type,
          items: [
            SalesInvoiceItemsCompanion.insert(
              invoiceId: 0,
              productId: product,
              quantity: 1,
              unitPrice: price,
              total: price,
              costPrice: const Value(5),
            ),
          ],
        );
    final before = await footprint();
    for (final customer in [null, cashId]) {
      for (final paid in [0.0, 12.34, 12.342]) {
        await expectLater(direct(paid: paid, customer: customer),
            throwsA(predicate((e) =>
                '$e'.contains(kCustomerRequiredForCreditCode) &&
                '$e'.contains(_ownerText))));
      }
    }
    expect(await footprint(), before);
    await direct(paid: price);
    await expectCashCustomerClean();
  });

  test('تحويل أمر بيع بلا عميل بقيمة فلوس قليلة يُرفض (آجل بالكامل)', () async {
    for (final customer in [null, cashId]) {
      final so = await w.db.into(w.db.salesOrders).insert(
          SalesOrdersCompanion.insert(
            orderNumber: 'SO-C1-$customer',
            customerId: Value(customer),
            warehouseId: w.warehouseId,
            orderDate: DateTime(2026, 12, 26),
            subtotal: const Value(0.008),
            total: const Value(0.008),
            status: const Value('confirmed'),
          ));
      await w.db.into(w.db.salesOrderItems).insert(
          SalesOrderItemsCompanion.insert(
            orderId: so,
            productId: product,
            quantity: 1,
            unitPrice: 0.008,
            total: 0.008,
          ));
      final before = await footprint();
      await expectLater(w.db.convertSalesOrderToInvoice(so),
          throwsA(predicate((e) => '$e'.contains(_ownerText))));
      expect(await footprint(), before);
    }
  });

  group('تعديل فاتورة نقدية محفوظة', () {
    Future<void> edit(int id, double qty, double paid, {int? customer}) async {
      await w.grant(PermissionCodes.modifyLockedInvoice);
      await w.container.read(salesRepositoryProvider).updateFullSalesInvoice(
        invoiceId: id,
        userId: w.userId,
        customerId: customer,
        warehouseId: w.warehouseId,
        paid: paid,
        paymentMethod: 'cash',
        items: [w.line(product, qty, price)],
      );
    }

    final rejects = throwsA(predicate((e) => '$e'.contains(_ownerText)));

    test('رفع الكمية دون دفع الفرق يُرفض بلا أثر، ومع دفعه يُقبل', () async {
      final sale = await w.sales
          .completeSalesTransaction(request(paid: price, cash: price));
      final before = await footprint();
      for (final customer in [null, cashId]) {
        await expectLater(edit(sale.invoiceId!, 2, price, customer: customer), rejects);
        await expectLater(
            edit(sale.invoiceId!, 1, price - 0.001, customer: customer), rejects);
      }
      expect(await footprint(), before);

      await edit(sale.invoiceId!, 2, price * 2, customer: cashId);
      await expectCashCustomerClean();
    });

    test('نزع العميل المسجَّل عن فاتورة عليها باقٍ يُرفض', () async {
      final c = await w.addCustomer('مسجَّل');
      final sale = await w.sales
          .completeSalesTransaction(request(paid: 10, cash: 10, customerId: c));
      final before = await footprint();
      await expectLater(edit(sale.invoiceId!, 1, 10), rejects);
      await expectLater(edit(sale.invoiceId!, 1, 10, customer: cashId), rejects);
      expect(await footprint(), before);
    });

    test('مرتجع ثم تعديل: لا باقٍ ينشأ على العميل النقدي', () async {
      final sale = await w.sales
          .completeSalesTransaction(request(paid: price, cash: price));
      expect(await w.returnItems(sale.invoiceId!, product, 1), isTrue);
      final before = await footprint();
      await expectLater(
          edit(sale.invoiceId!, 3, price, customer: cashId), throwsA(anything));
      expect(await footprint(), before);
      await expectCashCustomerClean();
    });

    test('مسار الـDAO للتعديل يطبّق القاعدة نفسها', () async {
      final sale = await w.sales
          .completeSalesTransaction(request(paid: price, cash: price));
      final before = await footprint();
      await w.grant(PermissionCodes.modifyLockedInvoice);
      await expectLater(
        w.db.updateSalesInvoice(
          invoiceId: sale.invoiceId!,
          subtotal: price * 2,
          discount: 0,
          tax: 0,
          total: price * 2,
          paid: price,
          paymentMethod: 'cash',
          userId: w.userId,
          items: [
            SalesInvoiceItemsCompanion.insert(
              invoiceId: sale.invoiceId!,
              productId: product,
              quantity: 2,
              unitPrice: price,
              total: price * 2,
            ),
          ],
        ),
        rejects,
      );
      expect(await footprint(), before);
    });
  });

  group('كشف البيانات القديمة (قراءة فقط)', () {
    test('يذكر فاتورة قديمة ناقصة ولا يعدّلها، ويتجاهل المسجَّل', () async {
      final old = await w.sales
          .completeSalesTransaction(request(paid: price, cash: price));
      final c = await w.addCustomer('مسجَّل');
      await w.sales.completeSalesTransaction(
          request(paid: 1, cash: 1, customerId: c));
      expect(await w.db.getCashCustomerShortfalls(), isEmpty);
      // فاتورةٌ من نسخة سابقة: كان النقصُ يُقبل.
      await w.db.customStatement(
          'UPDATE sales_invoices SET paid = 12.34 WHERE id = ${old.invoiceId}');
      final before = await footprint();
      final found = await w.db.getCashCustomerShortfalls();
      expect(found.single.invoiceId, old.invoiceId);
      expect(FinancialUtils.toMinorUnits(found.single.remaining), 3);
      expect(await footprint(), before);
    });

    test('الفحص ينبّه المدير مرةً واحدة ما دام التنبيه غير مقروء', () async {
      final old = await w.sales
          .completeSalesTransaction(request(paid: price, cash: price));
      await w.db.customStatement(
          'UPDATE sales_invoices SET paid = 12.34 WHERE id = ${old.invoiceId}');
      await w.db.reportCashCustomerShortfalls();
      await w.db.reportCashCustomerShortfalls();
      final n = await (w.db.select(w.db.notifications)
            ..where((x) => x.relatedEntityType.equals('cash_customer_shortfall')))
          .get();
      expect(n.length, 1);
      expect(n.single.body, contains('1'));
    });
  });
}
