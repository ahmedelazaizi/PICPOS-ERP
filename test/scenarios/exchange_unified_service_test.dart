// الاستبدال الموحَّد (بفاتورة وبلا فاتورة) على قاعدةٍ حقيقيةٍ في الذاكرة.
// يُقاس: الفرقُ والدرج، المخزون، التكلفةُ لا تتغيّر، القيودُ متوازنة،
// الربطُ بين المستندَين وظهورُ المردود في سجلّ المرتجعات، وسياسةُ «بلا فاتورة».
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:picpos_erp/data/repositories/exchange_repository_impl.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/domain/models/exchange_payment.dart';
import 'package:picpos_erp/domain/models/exchange_settlement.dart';
import 'package:picpos_erp/domain/models/no_invoice_return_policy.dart';
import 'package:picpos_erp/domain/printing/cash_tender_tag.dart';

import 'scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late ExchangeRepositoryImpl ex;

  setUp(() async {
    w = await ScenarioWorld.create();
    ex = w.container.read(exchangeRepositoryProvider);
  });
  tearDown(() => w.dispose());

  Future<double> cost(int p) async =>
      (await w.db.getProductById(p))!.costPrice;

  Future<ProductEntity> entity(int id) async {
    final p = (await w.db.getProductById(id))!;
    return ProductEntity(
        id: p.id,
        name: p.name,
        code: p.code,
        salePrice: p.salePrice,
        costPrice: p.costPrice,
        currentStock: p.currentStock,
        minStock: p.minStock,
        trackInventory: p.trackInventory);
  }

  /// فاتورةٌ أصليةٌ بـ[qty] من [p] بسعر 100 — ثم تُرجَع منها كلُّ الاستبدالات.
  Future<({SalesInvoiceData inv, int itemId})> original(int p,
      {double qty = 2, int? customerId, String method = 'cash'}) async {
    final r = await w.sell([w.line(p, qty, 100)],
        customerId: customerId, method: method);
    final inv = (await w.db.getSalesInvoiceById(r.invoiceId!))!;
    final items = await w.db.getSalesInvoiceItems(inv.id);
    return (inv: inv, itemId: items.first.id);
  }

  Future<ExchangeResult> withInvoice(
    SalesInvoiceData inv,
    Map<int, double> qty,
    int oldProduct,
    List<dynamic> repl, {
    int? customerId,
    ExchangeDifferencePayment pay = ExchangeDifferencePayment.cash,
  }) async =>
      ex.processExchange(
        originalInvoice: inv,
        returnQuantities: qty,
        returnProductCache: {oldProduct: await entity(oldProduct)},
        replacementItems: List.from(repl),
        warehouseId: w.warehouseId,
        userId: w.userId,
        userName: 'كاشير',
        taxEnabled: false,
        customerId: customerId,
        differencePayment: pay,
      );

  group('بفاتورة', () {
    test('وسم النقد يبقى قابلاً لإعادة الطباعة بعد الاستبدال', () async {
      final a = await w.addProduct('TAG-OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('TAG-NEW', price: 80, cost: 50, stock: 10);
      final o = await original(a);
      final taggedNotes = CashTenderTag.appendTo(
        o.inv.notes,
        CashTenderTag.forDue(tendered: 150, due: 100)!,
      );
      await (w.db.update(w.db.salesInvoices)
            ..where((row) => row.id.equals(o.inv.id)))
          .write(SalesInvoicesCompanion(notes: Value(taggedNotes)));
      final originalInvoice = (await w.db.getSalesInvoiceById(o.inv.id))!;
      await withInvoice(originalInvoice, {o.itemId: 1}, a, [w.line(b, 1, 80)]);
      final afterExchange = (await w.db.getSalesInvoiceById(o.inv.id))!;
      final receipt = CashTenderTag.forReceipt(afterExchange.notes)!;
      expect(receipt, contains('المستلَم: 150.000'));
      expect(receipt, contains('الباقي: 50.000'));
    });
    test('بديلٌ أرخص ⇒ ردّ الفرق من الدرج، التكلفةُ والمخزونُ دقيقان', () async {
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('NEW', price: 80, cost: 50, stock: 10);
      final o = await original(a);
      final drawer = await w.safeBalance();
      final costA = await cost(a);
      final costB = await cost(b);
      final stockA = await w.whQty(a, w.warehouseId);

      final r = await withInvoice(o.inv, {o.itemId: 1}, a, [w.line(b, 1, 80)]);

      expect(r.direction, ExchangeCashDirection.refund);
      expect(r.difference, closeTo(20, kEps));
      expect(await w.safeBalance(), closeTo(drawer - 20, kEps));
      expect(await w.whQty(a, w.warehouseId), closeTo(stockA + 1, kEps));
      expect(await w.whQty(b, w.warehouseId), closeTo(9, kEps));
      expect(await cost(a), costA, reason: 'المرتجع لا يغيّر التكلفة');
      expect(await cost(b), costB);
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('بديلٌ أغلى ⇒ يدفع العميل الفرق؛ ومتساوٍ ⇒ الدرج لا يتحرّك', () async {
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('NEW', price: 130, cost: 70, stock: 10);
      final c = await w.addProduct('EQ', price: 100, cost: 55, stock: 10);
      final o = await original(a, qty: 3);
      var drawer = await w.safeBalance();

      var r = await withInvoice(o.inv, {o.itemId: 1}, a, [w.line(b, 1, 130)]);
      expect(r.direction, ExchangeCashDirection.collect);
      expect(r.difference, closeTo(30, kEps));
      expect(await w.safeBalance(), closeTo(drawer + 30, kEps));

      drawer = await w.safeBalance();
      r = await withInvoice(o.inv, {o.itemId: 1}, a, [w.line(c, 1, 100)]);
      expect(r.direction, ExchangeCashDirection.none);
      expect(await w.safeBalance(), closeTo(drawer, kEps),
          reason: 'لا فرقَ ⇒ لا أثرَ صافياً على الدرج');
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('كميةٌ جزئيةٌ وأسطرٌ متعدّدة', () async {
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('N1', price: 40, cost: 20, stock: 10);
      final c = await w.addProduct('N2', price: 25, cost: 10, stock: 10);
      final o = await original(a, qty: 4);
      final drawer = await w.safeBalance();
      final r = await withInvoice(
          o.inv, {o.itemId: 2}, a, [w.line(b, 2, 40), w.line(c, 1, 25)]);
      // مردود 200، بديل 105 ⇒ ردّ 95.
      expect(r.returnTotal, closeTo(200, kEps));
      expect(r.saleTotal, closeTo(105, kEps));
      expect(await w.safeBalance(), closeTo(drawer - 95, kEps));
      expect(await w.whQty(b, w.warehouseId), closeTo(8, kEps));
      expect(await w.whQty(c, w.warehouseId), closeTo(9, kEps));
    });

    test('تجاوزُ المباع − المرتجع سلفاً مرفوضٌ بلا أثر', () async {
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('NEW', price: 80, cost: 50, stock: 10);
      final o = await original(a, qty: 2);
      await withInvoice(o.inv, {o.itemId: 2}, a, [w.line(b, 1, 80)]);
      final drawer = await w.safeBalance();
      await expectLater(
        withInvoice(o.inv, {o.itemId: 1}, a, [w.line(b, 1, 80)]),
        throwsA(anything),
      );
      expect(await w.safeBalance(), closeTo(drawer, kEps));
    });

    test('عميلٌ آجل: الفرقُ على حسابه، والدرجُ لا يتحرّك', () async {
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('NEW', price: 130, cost: 70, stock: 10);
      final cust = await w.addCustomer('عميل');
      final o = await original(a);
      final drawer = await w.safeBalance();
      final bal = await w.partyBalance(cust);
      await withInvoice(o.inv, {o.itemId: 1}, a, [w.line(b, 1, 130)],
          customerId: cust, pay: ExchangeDifferencePayment.credit);
      expect(await w.partyBalance(cust), closeTo(bal + 30, kEps));
      expect(await w.safeBalance(), closeTo(drawer, kEps));
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('فرقٌ بالبطاقة ⇒ الخزنةُ البنكيةُ تزيد والدرجُ ثابت', () async {
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('NEW', price: 130, cost: 70, stock: 10);
      final bank = (await w.db.getDefaultSafeByType('bank'))!.id;
      final o = await original(a);
      final drawer = await w.safeBalance();
      final bankBefore = await w.safeBalance(bank);
      await withInvoice(o.inv, {o.itemId: 1}, a, [w.line(b, 1, 130)],
          pay: ExchangeDifferencePayment.card);
      expect(await w.safeBalance(bank), closeTo(bankBefore + 30, kEps));
      expect(await w.safeBalance(), closeTo(drawer, kEps));
    });
  });

  group('بلا فاتورة', () {
    Future<ExchangeResult> noInv(int oldP, double qty, double credit,
        List<dynamic> repl,
        {bool approved = false, ExchangeDifferencePayment? pay}) async {
      return ex.processExchange(
        noInvoiceReturnItems: [w.line(oldP, qty, credit)],
        replacementItems: List.from(repl),
        warehouseId: w.warehouseId,
        userId: w.userId,
        userName: 'كاشير',
        taxEnabled: false,
        managerApproved: approved,
        differencePayment: pay ?? ExchangeDifferencePayment.cash,
      );
    }

    test('صنفٌ سبق بيعُه ⇒ مسموح؛ التكلفةُ ثابتة، الربطُ والسجلّ والوردية',
        () async {
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 10);
      final b = await w.addProduct('NEW', price: 130, cost: 70, stock: 10);
      await original(a, qty: 2); // يجعل المباعَ مسجَّلاً في هذا النظام
      final drawer = await w.safeBalance();
      final costA = await cost(a);
      final stockA = await w.whQty(a, w.warehouseId);

      final r = await noInv(a, 1, 100, [w.line(b, 1, 130)]);

      expect(r.noInvoice, isTrue);
      expect(r.direction, ExchangeCashDirection.collect);
      expect(r.difference, closeTo(30, kEps));
      expect(await w.safeBalance(), closeTo(drawer + 30, kEps));
      expect(await w.whQty(a, w.warehouseId), closeTo(stockA + 1, kEps));
      expect(await w.whQty(b, w.warehouseId), closeTo(9, kEps));
      expect(await cost(a), costA, reason: 'لا تُغيَّر تكلفةُ الصنف بمرتجع');
      expect(await w.unbalancedEntries(), isEmpty);

      // مستنداهما مرتبطان بنفس المفتاح ويظهر المردودُ في سجلّ المرتجعات.
      final ret = (await w.db.getSalesInvoiceById(r.returnDocumentId))!;
      final sale = (await w.db.getSalesInvoiceById(r.saleInvoiceId))!;
      expect(ret.saleType, 'return');
      expect(ret.notes, contains('|exch:${r.exchangeKey}'));
      expect(ret.notes, contains('|exsale:${r.saleInvoiceId}'));
      expect(sale.notes, contains('|exret:${r.returnDocumentId}'));
      final from = DateTime.now().subtract(const Duration(days: 1));
      final to = DateTime.now().add(const Duration(days: 1));
      final docs = await w.db.getSalesReturns(from, to);
      expect(docs.any((d) => d.id == r.returnDocumentId), isTrue,
          reason: 'يظهر في قائمة فواتير المرتجعات');
      final hist = await w.db.getSalesReturnHistoryEntries(from, to);
      expect(hist, isNotEmpty);

      // إجماليّات الوردية: المردودُ نقداً.
      final agg = await w.db.getShiftClosingAggregates(
          userId: w.userId, includeAllUsers: true);
      expect(agg.returnsCash, closeTo(100, kEps));
    });

    test('صنفٌ لم يُبَع قطّ + السياسة true ⇒ رفضٌ بسببٍ قابلٍ للتصرّف بلا أثر',
        () async {
      final a = await w.addProduct('NEVER', price: 100, cost: 60, stock: 0);
      final b = await w.addProduct('NEW', price: 130, cost: 70, stock: 10);
      final drawer = await w.safeBalance();
      Object? err;
      try {
        await noInv(a, 1, 100, [w.line(b, 1, 130)]);
      } catch (e) {
        err = e;
      }
      expect(err, isNotNull);
      expect(err.toString(), contains('المتاح: 0'));
      expect(err.toString(), contains('اشتراط سبق البيع'));
      expect(await w.safeBalance(), closeTo(drawer, kEps));
      expect(await w.whQty(b, w.warehouseId), closeTo(10, kEps));
      expect(await w.whQty(a, w.warehouseId), closeTo(0, kEps));
    });

    test('السياسة false ⇒ مسموحٌ ولو لم يُبَع الصنف', () async {
      await w.db.setSetting(kNoInvoiceReturnRequireSoldKey, 'false');
      final a = await w.addProduct('NEVER', price: 100, cost: 60, stock: 0);
      final b = await w.addProduct('NEW', price: 100, cost: 70, stock: 10);
      final costA = await cost(a);
      final r = await noInv(a, 1, 100, [w.line(b, 1, 100)]);
      expect(r.direction, ExchangeCashDirection.none);
      expect(await w.whQty(a, w.warehouseId), closeTo(1, kEps));
      expect(await cost(a), costA);
      expect(await w.unbalancedEntries(), isEmpty);
    });

    test('فوق السقف يلزم مسؤول ثم يمرّ بموافقته', () async {
      await w.db.setSetting(kNoInvoiceReturnRequireSoldKey, 'false');
      final a = await w.addProduct('BIG', price: 600, cost: 300, stock: 0);
      final b = await w.addProduct('NEW', price: 700, cost: 300, stock: 10);
      final drawer = await w.safeBalance();
      await expectLater(
        noInv(a, 1, 600, [w.line(b, 1, 700)]),
        throwsA(isA<ExchangeApprovalRequiredException>()),
      );
      expect(await w.safeBalance(), closeTo(drawer, kEps));
      final r = await noInv(a, 1, 600, [w.line(b, 1, 700)], approved: true);
      expect(r.difference, closeTo(100, kEps));
      expect(await w.safeBalance(), closeTo(drawer + 100, kEps));
    });

    test('بديلٌ نافدٌ مرفوضٌ قبل أيّ كتابة', () async {
      await w.db.setSetting(kNoInvoiceReturnRequireSoldKey, 'false');
      final a = await w.addProduct('OLD', price: 100, cost: 60, stock: 0);
      final b = await w.addProduct('EMPTY', price: 100, cost: 70, stock: 0);
      final drawer = await w.safeBalance();
      await expectLater(noInv(a, 1, 100, [w.line(b, 1, 100)]),
          throwsA(isA<ExchangeStockUnavailableException>()));
      expect(await w.whQty(a, w.warehouseId), closeTo(0, kEps));
      expect(await w.safeBalance(), closeTo(drawer, kEps));
    });
  });
}
