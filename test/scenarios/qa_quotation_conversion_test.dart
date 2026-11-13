// QA بند ١ — تحويل عرض السعر إلى فاتورة عبر القاعدة الحقيقية في الذاكرة
// والمنسّق الحقيقيّ (SalesTransactionOrchestrator) من خلال
// QuotationConversionService.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/quotations/quotation_conversion_service.dart';

import 'package:picpos_erp/domain/repositories/sales_repository.dart' show SaleResult;
import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;
  late QuotationConversionService svc;

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('QC1', price: 100, cost: 60, stock: 50);
    svc = QuotationConversionService(w.db, w.sales.completeSalesTransaction);
  });
  tearDown(() => w.dispose());

  Future<int> makeQuotation({
    List<({int product, double qty, double price, double disc, double rate})>?
        lines,
    int? customerId,
    DateTime? validity,
    double headerDiscount = 20,
  }) async {
    lines ??= [(product: product, qty: 2, price: 100, disc: 10, rate: 14)];
    final id = await w.db.insertQuotation(
      QuotationsCompanion.insert(
        quotationNumber: 'Q-T-${DateTime.now().microsecondsSinceEpoch}',
        customerId: Value(customerId),
        warehouseId: w.warehouseId,
        userId: w.userId,
        quotationDate: DateTime.now(),
        validityDate: Value(validity ?? DateTime.now().add(const Duration(days: 7))),
        subtotal: const Value(200),
        discount: Value(headerDiscount),
        tax: const Value(25.2),
        total: const Value(205.2),
      ),
      [
        for (final l in lines)
          QuotationItemsCompanion.insert(
            quotationId: 0,
            productId: l.product,
            quantity: l.qty,
            unitPrice: l.price,
            discount: Value(l.disc),
            total: l.qty * l.price,
            taxRate: Value(l.rate),
            taxAmount: const Value(25.2),
          ),
      ],
    );
    return id;
  }

  Future<int> invoiceCount() async => (await w.db
          .customSelect('select count(*) c from sales_invoices')
          .getSingle())
      .data['c'] as int;

  Future<QuotationData> q(int id) async =>
      (await w.db.getQuotationById(id))!;

  test('تحويل بأصناف وخصم وضريبة: يحفظ السعر والخصم والضريبة ويربط المستندين',
      () async {
    final qid = await makeQuotation();
    final r = await svc.convertDirect(
        quotationId: qid, userId: w.userId, warehouseId: w.warehouseId);
    expect(r.alreadyConverted, isFalse);
    final inv = (await (w.db.select(w.db.salesInvoices)
              ..where((t) => t.id.equals(r.invoiceId)))
            .getSingle());
    expect(inv.total, closeTo(205.2, kEps));
    expect(inv.tax, closeTo(25.2, kEps));
    expect(inv.discount, closeTo(20, kEps));
    final row = await q(qid);
    expect(row.status, 'converted');
    expect(row.convertedToInvoiceId, r.invoiceId);
    expect(await w.stock(product), closeTo(48, kEps));
    final items = await w.db.getSalesInvoiceItems(r.invoiceId);
    expect(items.single.unitPrice, 100);
  });

  test('بعميل آجل: يُرحَّل رصيد العميل', () async {
    final c = await w.addCustomer('عميل عرض');
    final qid = await makeQuotation(customerId: c);
    final r = await svc.convertDirect(
        quotationId: qid,
        userId: w.userId,
        warehouseId: w.warehouseId,
        paymentMethod: 'credit');
    expect(r.invoiceId, greaterThan(0));
    expect(await w.partyBalance(c), closeTo(205.2, kEps));
  });

  test('تحويل ثانٍ (نقرة مكرَّرة لاحقة) يعيد الفاتورة نفسها بلا مكرَّر', () async {
    final qid = await makeQuotation();
    final a = await svc.convertDirect(
        quotationId: qid, userId: w.userId, warehouseId: w.warehouseId);
    final b = await svc.convertDirect(
        quotationId: qid, userId: w.userId, warehouseId: w.warehouseId);
    expect(b.alreadyConverted, isTrue);
    expect(b.invoiceId, a.invoiceId);
    expect(await invoiceCount(), 1);
    expect(await w.stock(product), closeTo(48, kEps));
  });

  test('نقرتان متزامنتان: فاتورة واحدة والأخرى تُرفَض/تُعاد بوضوح', () async {
    final qid = await makeQuotation();
    final results = await Future.wait([
      svc
          .convertDirect(
              quotationId: qid, userId: w.userId, warehouseId: w.warehouseId)
          .then<Object>((v) => v, onError: (Object e) => e),
      svc
          .convertDirect(
              quotationId: qid, userId: w.userId, warehouseId: w.warehouseId)
          .then<Object>((v) => v, onError: (Object e) => e),
    ]);
    expect(await invoiceCount(), 1);
    expect(results.whereType<QuotationConversionResult>(), isNotEmpty);
    expect((await q(qid)).status, 'converted');
  });

  test('عرض منتهي الصلاحية يُرفَض ويبقى مسودة', () async {
    final qid = await makeQuotation(
        validity: DateTime.now().subtract(const Duration(days: 3)));
    await expectLater(
        svc.convertDirect(
            quotationId: qid, userId: w.userId, warehouseId: w.warehouseId),
        throwsA(isA<QuotationConversionException>()
            .having((e) => e.message, 'm', contains('انتهت صلاحية'))));
    expect((await q(qid)).status, 'draft');
    expect(await invoiceCount(), 0);
    // وبتجاوزٍ صريح يمكن التحويل.
    final r = await svc.convertDirect(
        quotationId: qid,
        userId: w.userId,
        warehouseId: w.warehouseId,
        allowExpired: true);
    expect(r.invoiceId, greaterThan(0));
  });

  test('صنف موقوف أو محذوف: رفضٌ واضحٌ بلا أثر', () async {
    final qid = await makeQuotation();
    await (w.db.update(w.db.products)..where((p) => p.id.equals(product)))
        .write(const ProductsCompanion(isActive: Value(false)));
    await expectLater(
        svc.convertDirect(
            quotationId: qid, userId: w.userId, warehouseId: w.warehouseId),
        throwsA(isA<QuotationConversionException>()
            .having((e) => e.message, 'm', contains('محذوف أو موقوف'))));
    expect((await q(qid)).status, 'draft');
    expect(await invoiceCount(), 0);
  });

  test('عجز مخزون: إمّا تحويلٌ كاملٌ أو لا أثر — لا حالة وسطى', () async {
    final qid = await makeQuotation(
        lines: [(product: product, qty: 500, price: 100, disc: 0, rate: 0)],
        headerDiscount: 0);
    Object? err;
    QuotationConversionResult? ok;
    try {
      ok = await svc.convertDirect(
          quotationId: qid, userId: w.userId, warehouseId: w.warehouseId);
    } catch (e) {
      err = e;
    }
    final row = await q(qid);
    if (ok != null) {
      expect(row.status, 'converted');
      expect(await invoiceCount(), 1);
    } else {
      expect(err, isA<QuotationConversionException>());
      expect(row.status, 'draft');
      expect(await invoiceCount(), 0);
      expect(await w.stock(product), closeTo(50, kEps));
    }
  });

  test('فشل بيع داخل المعاملة يتراجع عن كل شيء', () async {
    final qid = await makeQuotation();
    final failing = QuotationConversionService(w.db, (req) async {
      await w.sales.completeSalesTransaction(req); // يُكتب ثم نفشل
      return SaleResult.failure('فشل مصطنع');
    });
    await expectLater(
        failing.convertDirect(
            quotationId: qid, userId: w.userId, warehouseId: w.warehouseId),
        throwsA(isA<QuotationConversionException>()));
    expect((await q(qid)).status, 'draft');
    expect(await invoiceCount(), 0);
    expect(await w.stock(product), closeTo(50, kEps));
  });

  test('عرض كبير (150 سطراً) يكتمل خلال مهلة معقولة', () async {
    final ids = <int>[];
    for (var i = 0; i < 150; i++) {
      ids.add(await w.addProduct('BIG$i', price: 10, cost: 5, stock: 100));
    }
    // DEFECT-010: رأسُ العرض ثابتٌ (205.2) والأسطرُ 1500 ⇒ باقٍ غير مسدَّد يتطلّب عميلاً.
    final qid = await makeQuotation(
        customerId: await w.addCustomer('عميل عرض كبير'),
        lines: [
          for (final p in ids) (product: p, qty: 1, price: 10, disc: 0, rate: 0)
        ],
        headerDiscount: 0);
    final sw = Stopwatch()..start();
    final r = await svc
        .convertDirect(
            quotationId: qid, userId: w.userId, warehouseId: w.warehouseId)
        .timeout(const Duration(seconds: 60));
    expect(r.invoiceId, greaterThan(0));
    expect(sw.elapsed.inSeconds, lessThan(60));
  });

  test('توثيق العطل السابق: التسلسل القديم (فاتورة ثم قلب حالة) يكرّر الفاتورة',
      () async {
    final qid = await makeQuotation();
    // القلبُ فشل صامتاً في القديم ⇒ العرض بقي draft ⇒ ضغطةٌ ثانية = فاتورة ثانية.
    // هنا نحاكي: الفاتورة تُنشأ مرّتين لأنّ لا شيءَ يمنعها خارج الخدمة.
    for (var i = 0; i < 2; i++) {
      final r = await w.sales.completeSalesTransaction(SaleRequest(
        items: [w.line(product, 1, 100)],
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: 'cash',
        paidAmount: 100,
        taxEnabled: false,
        quotationId: qid, // مُتجاهَلٌ في المنسّق: لا ربط ولا حارس
      ));
      expect(r.isSuccess, isTrue);
    }
    expect(await invoiceCount(), 2);
    expect((await q(qid)).status, 'draft');
  });
}
