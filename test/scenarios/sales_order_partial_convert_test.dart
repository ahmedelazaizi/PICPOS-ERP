// P3-ج2 (schema 201 §4/§5/§6، الملحق أ-9): التحويل الجزئي لطلب البيع إلى فاتورة،
// الإلغاءُ بسبب (الجزءُ غير المفوتر فقط)، حذفُ المسودة، وتحويلُ العرض جزئياً إلى
// طلب. القاعدةُ حقيقية (ScenarioWorld)؛ الأرقامُ بثلاث خانات.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';

import 'scenario_world.dart';

String f3(num v) => v.toStringAsFixed(3);

void main() {
  late ScenarioWorld w;
  late int customer;

  setUp(() async {
    w = await ScenarioWorld.create();
    customer = await w.addCustomer('عميل جزئي');
  });
  tearDown(() => w.dispose());

  Future<int> newOrder(List<(int, double)> lines, {int? cust}) =>
      w.db.createSalesOrder(
        customerId: cust ?? customer,
        warehouseId: w.warehouseId,
        orderDate: DateTime.now(),
        userId: w.userId,
        items: [
          for (final (p, q) in lines)
            SalesOrderItemsCompanion.insert(
              orderId: 0,
              productId: p,
              quantity: q,
              unitPrice: 100,
              total: q * 100,
            ),
        ],
      );

  Future<List<SalesOrderItem>> itemsOf(int id) => w.db.getSalesOrderItems(id);
  Future<SalesOrderData> order(int id) async => (await w.db.getSalesOrderById(id))!;
  Future<int> count(String t) async =>
      (await w.db.customSelect('select count(*) c from $t').getSingle()).data['c'] as int;

  Future<int> confirmed(List<(int, double)> lines) async {
    final id = await newOrder(lines);
    await w.db.updateSalesOrderStatus(id, 'confirmed');
    return id;
  }

  group('(1) التحويل الجزئي من طلب إلى فاتورة', () {
    test('4.000 من 10.000 ثم 6.000: invoiced_qty وsales_order_id وآخر فاتورة والحالة', () async {
      final p = await w.addProduct('P1', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;

      final inv1 = await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 4});
      expect(f3((await itemsOf(so)).single.invoicedQty), '4.000');
      var o = await order(so);
      expect(o.status, 'confirmed', reason: 'المفوترُ جزئياً يبقى confirmed');
      expect(o.convertedToInvoiceId, inv1);
      final i1 = (await w.db.getSalesInvoiceById(inv1))!;
      expect(i1.salesOrderId, so);
      expect(f3(i1.total), '400.000');
      expect(f3((await w.db.getSalesInvoiceItems(inv1)).single.quantity), '4.000');
      expect(f3(await w.stock(p)), '46.000');

      final inv2 = await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 6});
      o = await order(so);
      expect(o.status, 'delivered', reason: 'كلُّ الأسطر مغطّاةٌ بالكمية الكاملة');
      expect(o.convertedToInvoiceId, inv2, reason: 'آخر فاتورة (توافق عميل 200)');
      final i2 = (await w.db.getSalesInvoiceById(inv2))!;
      expect(i2.salesOrderId, so);
      expect(f3(i2.total), '600.000');
      expect(f3(await w.stock(p)), '40.000');
      expect(await count('sales_invoices'), 2);
    });

    test('التجاوز: 7.000 بعد 4.000 من 10.000 ⇒ «تم تحويله مسبقاً» ولا فاتورة ولا أثر', () async {
      final p = await w.addProduct('P2', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;
      await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 4});
      final invoices = await count('sales_invoices');
      final stock = await w.stock(p);

      await expectLater(
        w.db.convertSalesOrderToInvoice(so, lines: {item.id: 7}),
        throwsA(predicate((e) => e.toString().contains('تم تحويله مسبقاً'))),
      );

      expect(await count('sales_invoices'), invoices);
      expect(f3(await w.stock(p)), f3(stock));
      expect(f3((await itemsOf(so)).single.invoicedQty), '4.000');
    });

    test('تزامن: تحويلان لنفس 6.000 من 10.000 ⇒ واحد ينجح والآخر «تم تحويله مسبقاً»', () async {
      final p = await w.addProduct('P3', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;
      final results = await Future.wait([
        w.db
            .convertSalesOrderToInvoice(so, lines: {item.id: 6})
            .then<Object>((v) => v)
            .catchError((Object e) => e),
        w.db
            .convertSalesOrderToInvoice(so, lines: {item.id: 6})
            .then<Object>((v) => v)
            .catchError((Object e) => e),
      ]);
      final ok = results.whereType<int>().length;
      final failed = results
          .where((r) => r is Exception && r.toString().contains('تم تحويله مسبقاً'))
          .length;
      expect(ok, 1);
      expect(failed, 1);
      expect(await count('sales_invoices'), 1);
      expect(f3((await itemsOf(so)).single.invoicedQty), '6.000');
      expect(f3(await w.stock(p)), '44.000');
    });

    test('سطران: تغطية سطر واحد كاملاً لا تجعل الطلب delivered', () async {
      final a = await w.addProduct('PA', cost: 60, stock: 50);
      final b = await w.addProduct('PB', cost: 60, stock: 50);
      final so = await confirmed([(a, 5), (b, 5)]);
      final items = await itemsOf(so);
      await w.db.convertSalesOrderToInvoice(so, lines: {items[0].id: 5});
      expect((await order(so)).status, 'confirmed');
      await w.db.convertSalesOrderToInvoice(so, lines: {items[1].id: 5});
      expect((await order(so)).status, 'delivered');
    });

    test('التحويل الكلي بعد جزئي يحوّل المتبقي فقط ويُكمل رأس الفاتورة', () async {
      final p = await w.addProduct('P4', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;
      final inv1 = await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 3});
      final inv2 = await w.db.convertSOToInvoice(so);
      expect(inv2, isNot(inv1));
      final i2 = (await w.db.getSalesInvoiceById(inv2))!;
      expect(f3((await w.db.getSalesInvoiceItems(inv2)).single.quantity), '7.000');
      expect(f3(i2.total), '700.000');
      expect((await order(so)).status, 'delivered');
      expect(f3(await w.stock(p)), '40.000');
      // وبعد الاكتمال: التكرار يعيد آخر فاتورة كما كان.
      expect(await w.db.convertSOToInvoice(so), inv2);
    });

    test('طلب غير معتمد أو ملغى لا يُحوَّل جزئياً', () async {
      final p = await w.addProduct('P5', cost: 60, stock: 50);
      final draft = await newOrder([(p, 10)]);
      final dItem = (await itemsOf(draft)).single;
      await expectLater(
          w.db.convertSalesOrderToInvoice(draft, lines: {dItem.id: 1}),
          throwsA(predicate((e) => e.toString().contains('معتمد'))));
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;
      await w.db.cancelSalesOrder(so, reason: 'سبب');
      await expectLater(
          w.db.convertSalesOrderToInvoice(so, lines: {item.id: 1}),
          throwsException);
      expect(await count('sales_invoices'), 0);
    });

    test('المخزون عند الفاتورة: 6.000 متاح و8.000 مطلوبة جزئياً ⇒ «غير كافية» ويتراجع invoiced_qty', () async {
      final p = await w.addProduct('P6', cost: 60, stock: 6);
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;
      await expectLater(
          w.db.convertSalesOrderToInvoice(so, lines: {item.id: 8}),
          throwsA(predicate((e) => e.toString().contains('غير كافية'))));
      expect(f3((await itemsOf(so)).single.invoicedQty), '0.000');
      expect(await count('sales_invoices'), 0);
      expect((await order(so)).convertedToInvoiceId, isNull);
    });
  });

  group('(2) إلغاء الطلب بسبب', () {
    test('السبب إلزامي، ويُكتب cancelled_at/by وcancel_reason', () async {
      final p = await w.addProduct('C1', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      await expectLater(w.db.cancelSalesOrder(so, reason: '  '), throwsException);
      await expectLater(w.db.cancelSalesOrder(so, reason: null), throwsException);
      expect((await order(so)).status, 'confirmed');
      await w.db.cancelSalesOrder(so, reason: 'طلب العميل الإلغاء', userId: w.userId);
      final o = await order(so);
      expect(o.status, 'cancelled');
      expect(o.cancelReason, 'طلب العميل الإلغاء');
      expect(o.cancelledBy, w.userId);
      expect(o.cancelledAt, isNotNull);
    });

    test('المفوترُ كلياً (delivered) لا يُلغى', () async {
      final p = await w.addProduct('C2', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      await w.db.convertSOToInvoice(so);
      await expectLater(w.db.cancelSalesOrder(so, reason: 'x'), throwsException);
      expect((await order(so)).status, 'delivered');
    });

    test('المفوترُ جزئياً: يُلغى الجزء غير المفوتر فقط؛ الفاتورة وinvoiced_qty باقيان ولا تفعيل', () async {
      final p = await w.addProduct('C3', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;
      final inv = await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 4});
      await w.db.cancelSalesOrder(so, reason: 'العميل اكتفى بـ4');
      final o = await order(so);
      expect(o.status, 'cancelled');
      expect(f3((await itemsOf(so)).single.invoicedQty), '4.000',
          reason: 'invoiced_qty يوثّق ما فُوتر');
      expect(o.convertedToInvoiceId, inv);
      expect(await w.db.getSalesInvoiceById(inv), isNotNull);
      expect(f3(await w.stock(p)), '46.000', reason: 'لا استرجاع للمخزون');
      await expectLater(
          w.db.updateSalesOrderStatus(so, 'draft'), throwsException);
      await expectLater(
          w.db.updateSalesOrderStatus(so, 'confirmed'), throwsException);
      await expectLater(
          w.db.convertSalesOrderToInvoice(so, lines: {item.id: 1}),
          throwsException);
    });

    test('المفوترُ جزئياً لا يُعاد إلى مسودة', () async {
      final p = await w.addProduct('C4', cost: 60, stock: 50);
      final so = await confirmed([(p, 10)]);
      final item = (await itemsOf(so)).single;
      await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 4});
      await expectLater(w.db.updateSalesOrderStatus(so, 'draft'), throwsException);
    });
  });

  group('حذف الطلب مادياً', () {
    test('المعتمد والمرسل لا يُحذفان؛ المسودة تُحذف', () async {
      final p = await w.addProduct('D1', cost: 60, stock: 50);
      final c = await confirmed([(p, 1)]);
      await expectLater(w.db.deleteDraftSalesOrderRows(c), throwsException);
      final s = await newOrder([(p, 1)]);
      await w.db.updateSalesOrderStatus(s, 'sent');
      await expectLater(w.db.deleteDraftSalesOrderRows(s), throwsException);
      final d = await newOrder([(p, 1)]);
      await w.db.deleteDraftSalesOrderRows(d);
      expect(await w.db.getSalesOrderById(d), isNull);
    });
  });

  group('(3) تحويل العرض إلى طلب بيع جزئياً', () {
    Future<(int, List<QuotationItem>)> newQuotation(int p,
        {String status = 'approved', double qty = 10}) async {
      final id = await w.db.insertQuotation(
        QuotationsCompanion.insert(
          quotationNumber: 'QUOT-${DateTime.now().microsecondsSinceEpoch}',
          warehouseId: w.warehouseId,
          userId: w.userId,
          quotationDate: DateTime.now(),
          customerId: Value(customer),
          subtotal: Value(qty * 100),
          total: Value(qty * 100),
          status: Value(status),
          repEmployeeId: const Value(7),
          customerRef: const Value('REF-55'),
        ),
        [
          QuotationItemsCompanion.insert(
              quotationId: 0, productId: p, quantity: qty, unitPrice: 100, total: qty * 100),
        ],
      );
      return (id, await w.db.getQuotationItems(id));
    }

    test('4.000 ثم 6.000: converted_qty وquotation_id والمندوب والمرجع ثم converted', () async {
      final p = await w.addProduct('Q1', cost: 60, stock: 50);
      final (q, items) = await newQuotation(p);
      final so1 = await w.db.convertQuotationToSalesOrderPartial(q, {items.single.id: 4});
      var qq = (await w.db.getQuotationById(q))!;
      expect(qq.status, 'approved', reason: 'يبقى معتمداً ويُشتقّ «محوَّل جزئياً»');
      expect(f3((await w.db.getQuotationItems(q)).single.convertedQty), '4.000');
      final o1 = await order(so1);
      expect(o1.quotationId, q);
      expect(o1.status, 'draft');
      expect(o1.repEmployeeId, 7);
      expect(o1.customerRef, 'REF-55');
      expect(f3(o1.total), '400.000');
      expect(f3((await itemsOf(so1)).single.quantity), '4.000');

      final so2 = await w.db.convertQuotationToSalesOrderPartial(q, {items.single.id: 6});
      qq = (await w.db.getQuotationById(q))!;
      expect(qq.status, 'converted');
      expect((await order(so2)).quotationId, q);
      expect(f3((await order(so2)).total), '600.000');
      expect(await count('sales_orders'), 2);
    });

    test('التجاوز ⇒ «تم تحويله مسبقاً» بلا طلب جديد', () async {
      final p = await w.addProduct('Q2', cost: 60, stock: 50);
      final (q, items) = await newQuotation(p);
      await w.db.convertQuotationToSalesOrderPartial(q, {items.single.id: 7});
      final before = await count('sales_orders');
      await expectLater(
        w.db.convertQuotationToSalesOrderPartial(q, {items.single.id: 4}),
        throwsA(predicate((e) => e.toString().contains('تم تحويله مسبقاً'))),
      );
      expect(await count('sales_orders'), before);
      expect(f3((await w.db.getQuotationItems(q)).single.convertedQty), '7.000');
    });

    test('تزامن: تحويلان لنفس 6.000 من 10.000 ⇒ واحد فقط', () async {
      final p = await w.addProduct('Q3', cost: 60, stock: 50);
      final (q, items) = await newQuotation(p);
      final r = await Future.wait([
        w.db
            .convertQuotationToSalesOrderPartial(q, {items.single.id: 6})
            .then<Object>((v) => v)
            .catchError((Object e) => e),
        w.db
            .convertQuotationToSalesOrderPartial(q, {items.single.id: 6})
            .then<Object>((v) => v)
            .catchError((Object e) => e),
      ]);
      expect(r.whereType<int>().length, 1);
      expect(await count('sales_orders'), 1);
    });

    test('غير المعتمد (مسودة) والملغى والمنتهي لا يُحوَّلون', () async {
      final p = await w.addProduct('Q4', cost: 60, stock: 50);
      final (d, di) = await newQuotation(p, status: 'draft');
      await expectLater(
          w.db.convertQuotationToSalesOrderPartial(d, {di.single.id: 1}), throwsException);
      final (c, ci) = await newQuotation(p);
      await w.db.cancelQuotation(c, reason: 'ألغي', userId: w.userId);
      await expectLater(
          w.db.convertQuotationToSalesOrderPartial(c, {ci.single.id: 1}), throwsException);
      final (x, xi) = await newQuotation(p);
      await (w.db.update(w.db.quotations)..where((t) => t.id.equals(x))).write(
          QuotationsCompanion(
              validityDate: Value(DateTime.now().subtract(const Duration(days: 3)))));
      await expectLater(
          w.db.convertQuotationToSalesOrderPartial(x, {xi.single.id: 1}), throwsException);
      expect(await count('sales_orders'), 0);
    });

    test('إلغاء العرض: سبب إلزامي + cancelled_at/by؛ والمحوَّل كلياً لا يُلغى', () async {
      final p = await w.addProduct('Q5', cost: 60, stock: 50);
      final (q, items) = await newQuotation(p);
      await expectLater(w.db.cancelQuotation(q, reason: ''), throwsException);
      await w.db.cancelQuotation(q, reason: 'السعر تغيّر', userId: w.userId);
      final qq = (await w.db.getQuotationById(q))!;
      expect(qq.status, 'cancelled');
      expect(qq.cancelReason, 'السعر تغيّر');
      expect(qq.cancelledBy, w.userId);
      expect(qq.cancelledAt, isNotNull);

      final (q2, i2) = await newQuotation(p);
      await w.db.convertQuotationToSalesOrderPartial(q2, {i2.single.id: 10});
      await expectLater(w.db.cancelQuotation(q2, reason: 'x'), throwsException);
      expect(items, isNotEmpty);
    });

    test('المتابعة التجارية: القيم الثلاث فقط وبمسار منفصل ولا تُشترط للتحويل', () async {
      final p = await w.addProduct('Q6', cost: 60, stock: 50);
      final (q, items) = await newQuotation(p);
      // لا متابعة ⇒ يُحوَّل.
      expect((await w.db.getQuotationById(q))!.followupStatus, isNull);
      for (final v in ['sent', 'accepted', 'rejected']) {
        await w.db.setQuotationFollowup(q, v);
        expect((await w.db.getQuotationById(q))!.followupStatus, v);
        expect((await w.db.getQuotationById(q))!.status, 'approved', reason: 'منفصلة عن status');
      }
      await expectLater(w.db.setQuotationFollowup(q, 'bogus'), throwsException);
      expect((await w.db.getQuotationById(q))!.followupStatus, 'rejected');
      await w.db.setQuotationFollowup(q, null);
      expect((await w.db.getQuotationById(q))!.followupStatus, isNull);
      await w.db.convertQuotationToSalesOrderPartial(q, {items.single.id: 1});
    });

    test('حذف الطلب المسودة المشتق يخفّض converted_qty ويعيد العرض معتمداً', () async {
      final p = await w.addProduct('Q7', cost: 60, stock: 50);
      final (q, items) = await newQuotation(p);
      final so = await w.db.convertQuotationToSalesOrderPartial(q, {items.single.id: 10});
      expect((await w.db.getQuotationById(q))!.status, 'converted');
      await w.db.deleteDraftSalesOrderRows(so);
      expect(await w.db.getSalesOrderById(so), isNull);
      expect(f3((await w.db.getQuotationItems(q)).single.convertedQty), '0.000');
      expect((await w.db.getQuotationById(q))!.status, 'approved');
      // ويُعاد التحويل بعدها.
      await w.db.convertQuotationToSalesOrderPartial(q, {items.single.id: 10});
    });
  });
}
