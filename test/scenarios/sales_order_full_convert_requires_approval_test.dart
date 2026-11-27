// P3-ج3 (قرار المالك 2026-11-26): التحويل الكلي لطلب البيع يشترط الاعتماد كالجزئي
// (`convertSOToInvoice` = `convertSalesOrderToInvoice(requireApproved: true)`).
// القاعدةُ حقيقية (ScenarioWorld)؛ الأرقامُ بثلاث خانات.
import 'package:flutter_test/flutter_test.dart';

import 'scenario_world.dart';

const _kRejection = 'لا يُحوَّل إلا طلب بيع معتمد';

String f3(num v) => v.toStringAsFixed(3);

void main() {
  late ScenarioWorld w;
  late int customer;

  setUp(() async {
    w = await ScenarioWorld.create();
    customer = await w.addCustomer('عميل كلي');
  });
  tearDown(() => w.dispose());

  Future<int> newOrder(int product, double qty) => w.db.createSalesOrder(
        customerId: customer,
        warehouseId: w.warehouseId,
        orderDate: DateTime.now(),
        userId: w.userId,
        items: [
          SalesOrderItemsCompanion.insert(
            orderId: 0,
            productId: product,
            quantity: qty,
            unitPrice: 100,
            total: qty * 100,
          ),
        ],
      );

  Future<int> count(String t) async =>
      (await w.db.customSelect('select count(*) c from $t').getSingle())
          .data['c'] as int;

  /// لقطةُ الأثر: فواتير وقيود وحركات مخزون.
  Future<List<int>> footprint() async => [
        await count('sales_invoices'),
        await count('journal_entries'),
        await count('stock_movements'),
      ];

  Future<SalesOrderData> order(int id) async =>
      (await w.db.getSalesOrderById(id))!;

  Matcher rejected() =>
      throwsA(predicate((e) => e.toString().contains(_kRejection)));

  for (final legacy in const ['draft', 'sent']) {
    test('تحويل كلي لطلب «$legacy» ⇒ يُرفض بالرسالة؛ لا فاتورة ولا خصم مخزون ولا أثر',
        () async {
      final p = await w.addProduct('F-$legacy', cost: 60, stock: 10);
      final so = await newOrder(p, 4);
      if (legacy == 'sent') await w.db.updateSalesOrderStatus(so, 'sent');
      final before = await footprint();

      await expectLater(w.db.convertSOToInvoice(so), rejected());

      expect(await footprint(), before);
      expect(f3(await w.stock(p)), '10.000');
      final o = await order(so);
      expect(o.status, legacy);
      expect(o.convertedToInvoiceId, isNull);
      expect(f3((await w.db.getSalesOrderItems(so)).single.invoicedQty), '0.000');
    });
  }

  test('الرسالةُ هي نفسها رسالةُ رفض التحويل الجزئي للمسودة', () async {
    final p = await w.addProduct('F-MSG', cost: 60, stock: 10);
    final so = await newOrder(p, 2);
    final item = (await w.db.getSalesOrderItems(so)).single;
    Object? full;
    Object? partial;
    try {
      await w.db.convertSOToInvoice(so);
    } catch (e) {
      full = e;
    }
    try {
      await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 1});
    } catch (e) {
      partial = e;
    }
    expect(full.toString(), partial.toString());
    expect(full.toString(), contains(_kRejection));
  });

  test('تحويل كلي بعد الاعتماد ⇒ ينجح كما كان: delivered وربط الفاتورة وخصم المخزون',
      () async {
    final p = await w.addProduct('F-OK', cost: 60, stock: 10);
    final so = await newOrder(p, 4);
    await expectLater(w.db.convertSOToInvoice(so), rejected());
    await w.db.updateSalesOrderStatus(so, 'confirmed');

    final inv = await w.db.convertSOToInvoice(so);

    final o = await order(so);
    expect(o.status, 'delivered');
    expect(o.convertedToInvoiceId, inv);
    expect(f3(await w.stock(p)), '6.000');
    expect(f3((await w.db.getSalesOrderItems(so)).single.invoicedQty), '4.000');
    expect(await count('sales_invoices'), 1);
    // المفوترُ كلياً: التكرار يعيد الفاتورة نفسها بلا خصم ثانٍ.
    expect(await w.db.convertSOToInvoice(so), inv);
    expect(await count('sales_invoices'), 1);
    expect(f3(await w.stock(p)), '6.000');
  });

  test('الملغى مرفوض (لا يُحوَّل)', () async {
    final p = await w.addProduct('F-CAN', cost: 60, stock: 10);
    final so = await newOrder(p, 3);
    await w.db.updateSalesOrderStatus(so, 'cancelled', reason: 'سبب');
    final before = await footprint();
    await expectLater(
        w.db.convertSOToInvoice(so),
        throwsA(predicate((e) => e.toString().contains('ملغي'))));
    expect(await footprint(), before);
    expect(f3(await w.stock(p)), '10.000');
  });

  test('الكلي لمعتمدٍ مفوترٍ جزئياً ⇒ يحوّل المتبقي فقط (القائم)', () async {
    final p = await w.addProduct('F-PART', cost: 60, stock: 50);
    final so = await newOrder(p, 10);
    await w.db.updateSalesOrderStatus(so, 'confirmed');
    final item = (await w.db.getSalesOrderItems(so)).single;
    final inv1 = await w.db.convertSalesOrderToInvoice(so, lines: {item.id: 3});

    final inv2 = await w.db.convertSOToInvoice(so);

    expect(inv2, isNot(inv1));
    expect(f3((await w.db.getSalesInvoiceItems(inv2)).single.quantity), '7.000');
    expect((await order(so)).status, 'delivered');
    expect(f3(await w.stock(p)), '40.000');
  });
}
