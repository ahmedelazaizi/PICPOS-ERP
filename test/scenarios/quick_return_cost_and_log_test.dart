// Quick-sale/returns report items 2, 3, 9:
//  * sales and sales returns never change product cost (selling price never
//    leaks into cost), a purchase does (weighted average);
//    (OWNER DECISION: no sales return — quick or invoice-linked — and no void
//    of a sale ever blends into / moves the average cost);
//  * the no-invoice quick return restocks the POS warehouse (movement at the
//    line cost) leaving the average cost untouched, posts balanced JE, refunds the safe, and is listed in the
//    returns history/report with an SRET/RET number.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/repositories/sales_repository.dart'
    show SaleResult;

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;

  setUp(() async {
    w = await ScenarioWorld.create();
    await w.db.setSetting('enable_negative_sales', 'true');
  });
  tearDown(() => w.dispose());

  Future<double> cost(int p) async => (await w.db.getProductById(p))!.costPrice;

  Future<SaleResult> quickReturn(int p, double qty, double price) =>
      w.sales.completeSalesTransaction(SaleRequest(
        items: [w.line(p, qty, price)],
        warehouseId: w.warehouseId,
        userId: w.userId,
        paymentMethod: 'cash',
        paidAmount: qty * price,
        cashAmount: qty * price,
        taxEnabled: false,
        isReturn: true,
        saleType: 'return',
        cashSafeId: w.cashSafeId,
      ));

  test('بيع ثم مرتجع سريع: التكلفة لا تتغير ولو اختلف سعر البيع', () async {
    final p = await w.addProduct('QR-1', price: 100, cost: 40, stock: 10);
    await w.sell([w.line(p, 3, 100)]);
    expect(await cost(p), closeTo(40, kEps), reason: 'البيع لا يمس التكلفة');
    final r = await quickReturn(p, 2, 100);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect(await cost(p), closeTo(40, kEps),
        reason: 'المرتجع بسعر البيع لا يمس التكلفة');
  });

  test('المرتجع السريع يعيد الكمية للمستودع بالتكلفة الحالية وبقيد متوازن',
      () async {
    final p = await w.addProduct('QR-2', price: 100, cost: 40, stock: 10);
    await w.sell([w.line(p, 4, 100)]); // stock 6, safe +400
    final safeBefore = await w.safeBalance();
    final r = await quickReturn(p, 3, 100);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect(await w.stock(p), closeTo(9, kEps));
    expect(await w.whQty(p, w.warehouseId), closeTo(9, kEps));
    expect(await w.safeBalance(), closeTo(safeBefore - 300, kEps));
    expect(await w.unbalancedEntries(), isEmpty);
    // COGS reversed at cost 40 × 3 (not at price).
    final mv = await (w.db.select(w.db.stockMovements)
          ..where((m) => m.productId.equals(p) & m.movementType.equals('return')))
        .get();
    expect(mv, isNotEmpty);
    expect(mv.first.unitCost, closeTo(40, kEps));
  });

  test('المرتجع السريع يظهر في سجل المرتجعات بترقيم صحيح', () async {
    final p = await w.addProduct('QR-3', price: 50, cost: 20, stock: 10);
    await w.sell([w.line(p, 2, 50)]);
    final r = await quickReturn(p, 1, 50);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    final from = DateTime.now().subtract(const Duration(days: 1));
    final to = DateTime.now().add(const Duration(days: 1));
    final list = await w.db.getSalesReturns(from, to);
    expect(list.where((i) => i.saleType == 'return'), hasLength(1));
    expect(list.first.invoiceNumber, startsWith('SRET-'));
    final entries = await w.db.getSalesReturnHistoryEntries(from, to);
    expect(entries, isNotEmpty);
  });

  test('الشراء يحدّث التكلفة بالمتوسط المرجح', () async {
    final p = await w.addProduct('QR-4', price: 100, cost: 40, stock: 10);
    await w.db.updateProductWAC(productId: p, newQuantity: 10, newUnitCost: 60);
    expect(await cost(p), closeTo(50, kEps));
  });

  test('مرتجع بسطر بلا تكلفة (مسار API/DAO) لا يخفّض متوسط التكلفة', () async {
    final p = await w.addProduct('QR-5', price: 100, cost: 40, stock: 10);
    await w.sell([w.line(p, 5, 100)]); // the no-invoice cap needs prior sales
    await w.db.createSalesInvoice(
      customerId: null,
      warehouseId: w.warehouseId,
      userId: w.userId,
      subtotal: 100,
      discount: 0,
      tax: 0,
      total: 100,
      paid: 100,
      paymentMethod: 'cash',
      saleType: 'return',
      cashSafeId: w.cashSafeId,
      items: [
        SalesInvoiceItemsCompanion.insert(
          invoiceId: 0,
          productId: p,
          quantity: 5,
          unitPrice: 20,
          total: 100,
        ),
      ],
    );
    expect(await cost(p), closeTo(40, kEps));
    final line = (await (w.db.select(w.db.salesInvoiceItems)..orderBy([(i) => OrderingTerm.desc(i.id)])).get()).first;
    expect(line.costPrice, closeTo(40, kEps));
  });

  test('المرتجع السريع يظهر في تقرير المرتجعات (بنطاق فرع) وتقرير الوردية وكشف العميل',
      () async {
    final cust = await w.addCustomer('عميل المرتجع');
    final p = await w.addProduct('QR-6', price: 50, cost: 20, stock: 10);
    await w.sell([w.line(p, 2, 50)], customerId: cust);
    final r = await w.sales.completeSalesTransaction(SaleRequest(
      items: [w.line(p, 1, 50)],
      customerId: cust,
      warehouseId: w.warehouseId,
      userId: w.userId,
      paymentMethod: 'cash',
      paidAmount: 50,
      cashAmount: 50,
      taxEnabled: false,
      isReturn: true,
      saleType: 'return',
      cashSafeId: w.cashSafeId,
    ));
    expect(r.isSuccess, isTrue, reason: r.errorMessage);

    final from = DateTime.now().subtract(const Duration(days: 1));
    final to = DateTime.now().add(const Duration(days: 1));

    // «تقرير مرتجعات المبيعات» (returnsRepo.getSalesReturnHistory) — unscoped
    // and scoped to the warehouse's branch, exactly as the screen calls it.
    final repo = w.container.read(returnsRepositoryProvider);
    final all = await repo.getSalesReturnHistory(fromDate: from, toDate: to);
    expect(all.where((i) => i.saleType == 'return'), hasLength(1));
    final branchId = (await w.db.getWarehouseById(w.warehouseId))?.branchId;
    if (branchId != null) {
      final scoped = await repo.getSalesReturnHistory(
          fromDate: from, toDate: to, allowedBranchIds: {branchId});
      expect(scoped.where((i) => i.saleType == 'return'), hasLength(1),
          reason: 'return must survive the branch-scope filter');
    }

    // Shift report: counted as a return, cash refunded.
    final agg = await w.db.getShiftClosingAggregates(
        userId: w.userId, includeAllUsers: true);
    expect(agg.returnsCount, 1);
    expect(agg.returnsCash, closeTo(50, kEps));

    // Customer statement lists the return document.
    final stmt = await w.db.getPartyStatement(cust);
    expect(
        stmt.any((e) =>
            e.description.contains('مرتجع') ||
            (e.invoiceNumber ?? '').contains('SRET')),
        isTrue,
        reason: 'return missing from the customer statement');
  });

  // ── OWNER DECISION: average cost is untouched by ANY sales return/void ────
  test('مرتجع سريع بلا فاتورة بعد أن رفع شراءٌ المتوسطَ إلى 12: يبقى 12 تماماً',
      () async {
    final p = await w.addProduct('QR-7', price: 100, cost: 10, stock: 10);
    await w.sell([w.line(p, 3, 100)]); // stock 7
    await w.db.updateProductWAC(productId: p, newQuantity: 7, newUnitCost: 14);
    expect(await cost(p), closeTo(12, kEps));
    final stockBefore = await w.stock(p);
    final r = await quickReturn(p, 1, 100);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect(await cost(p), 12.0, reason: 'المتوسط لا يتغير بأي مرتجع');
    expect(await w.stock(p), closeTo(stockBefore + 1, kEps),
        reason: 'الكمية تعود');
    expect(await w.unbalancedEntries(), isEmpty);
  });

  test('مرتجعات سريعة متكررة وجزئية: المتوسط ثابت والكمية تتراكم', () async {
    final p = await w.addProduct('QR-8', price: 100, cost: 10, stock: 10);
    await w.sell([w.line(p, 4, 100)]); // stock 6
    await w.db.updateProductWAC(productId: p, newQuantity: 6, newUnitCost: 14);
    final avg = await cost(p);
    for (var i = 0; i < 3; i++) {
      final r = await quickReturn(p, 1, 100);
      expect(r.isSuccess, isTrue, reason: r.errorMessage);
      expect(await cost(p), avg);
    }
    expect(await w.stock(p), closeTo(9, kEps));
    expect(await w.unbalancedEntries(), isEmpty);
  });

  test('إلغاء فاتورة بيع بعد تغيّر المتوسط: الكمية تعود والمتوسط لا يتحرك',
      () async {
    final p = await w.addProduct('QR-9', price: 100, cost: 10, stock: 10);
    final s = await w.sell([w.line(p, 3, 100)]); // frozen cost 10, stock 7
    await w.db.updateProductWAC(productId: p, newQuantity: 7, newUnitCost: 14);
    expect(await cost(p), closeTo(12, kEps));
    await w.db.voidSalesInvoice(s.invoiceId!, deletedBy: w.userId);
    expect(await cost(p), 12.0, reason: 'الإلغاء لا يمس المتوسط');
    expect(await w.stock(p), closeTo(10, kEps), reason: 'الكمية عادت');
    expect(await w.unbalancedEntries(), isEmpty);
  });

  test('مرتجع سريع بعد إلغاء فاتورة: المتوسط ثابت', () async {
    final p = await w.addProduct('QR-10', price: 100, cost: 10, stock: 10);
    final s = await w.sell([w.line(p, 2, 100)]);
    await w.sell([w.line(p, 2, 100)]);
    await w.db.updateProductWAC(productId: p, newQuantity: 6, newUnitCost: 14);
    final avg = await cost(p);
    await w.db.voidSalesInvoice(s.invoiceId!, deletedBy: w.userId);
    final r = await quickReturn(p, 1, 100);
    expect(r.isSuccess, isTrue, reason: r.errorMessage);
    expect(await cost(p), avg);
    expect(await w.unbalancedEntries(), isEmpty);
  });}
