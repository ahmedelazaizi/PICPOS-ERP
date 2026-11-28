// قرار الإدارة 2026-11-28 (م9): طلب البيع لا يحجز المخزون ولا يؤثر على السقف
// الائتماني؛ فحص السقف عند ترحيل الفاتورة فقط. كان `createSalesOrder` يرمي
// «تجاوز العميل الحد الائتماني» عند الإنشاء لمن لا يملك override_credit_limit.
import 'package:flutter_test/flutter_test.dart';

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late int product;
  late int customer;

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('CRO1', price: 100, cost: 60, stock: 100);
    customer = await w.addCustomer('عميل بسقف 1000');
    await w.db.customStatement(
        'UPDATE parties SET credit_limit = 1000 WHERE id = $customer');
  });
  tearDown(() => w.dispose());

  Future<int> order(double qty, {int? userId}) => w.db.createSalesOrder(
        customerId: customer,
        warehouseId: w.warehouseId,
        orderDate: DateTime.now(),
        userId: userId,
        items: [
          SalesOrderItemsCompanion.insert(
              orderId: 0,
              productId: product,
              quantity: qty,
              unitPrice: 100,
              total: qty * 100),
        ],
      );

  test('001 طلب 1500 لعميل سقفه 1000 بلا override ⇒ يُنشأ ويُحفظ بلا استثناء', () async {
    final id = await order(15, userId: w.userId);
    final row = (await w.db.getSalesOrderById(id))!;
    expect(row.total, closeTo(1500, kEps));
    expect(row.customerId, customer);
    expect(row.status, 'draft');
    // الطلب لا يمسّ الرصيد ولا المخزون.
    expect(await w.partyBalance(customer), closeTo(0, kEps));
    expect(await w.stock(product), closeTo(100, kEps));
  });

  test('002 بلا userId أيضاً (مسار بلا فاعل) ⇒ يُنشأ', () async {
    final id = await order(15);
    expect((await w.db.getSalesOrderById(id))!.total, closeTo(1500, kEps));
  });

  test('003 فحص السقف عند الفاتورة قائم: بيع آجل 1500 للعميل نفسه يُرفض', () async {
    await order(15, userId: w.userId); // الطلب لا يستهلك السقف
    final r = w.sellRaw([w.line(product, 15, 100)],
        customerId: customer, method: 'credit', paid: 0);
    await w.expectSaleRejected(r, 'الحد الائتماني');
    expect(await w.partyBalance(customer), closeTo(0, kEps));
    // وبيع آجل ضمن السقف (800) يمرّ رغم وجود طلب 1500 مفتوح: الطلب لا يؤثر على السقف.
    final ok = await w.sell([w.line(product, 8, 100)],
        customerId: customer, method: 'credit', paid: 0);
    expect(ok.isSuccess, isTrue);
    expect(await w.partyBalance(customer), closeTo(800, kEps));
  });
}
