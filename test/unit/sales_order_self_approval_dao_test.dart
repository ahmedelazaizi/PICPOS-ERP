// قرار الشركة م-14: «إذا كان المحرك معطّلاً يُسمح بالإنشاء والاعتماد حسب الصلاحيات؛
// ويُمنع الاعتماد الذاتي فقط حين المحرك مفعَّلاً». المحرك غير موجود الآن، فهذه الاختبارات
// (كانت تثبت المنع ثم حُوِّلت بتعليمات القائد) تثبت أن **DAO الطلب لا يمنع المنشئ**
// من اعتماد طلبه، وأن المنشئ يُختم من `createSalesOrder`. الدالة النقية `isSelfApproval`
// باقية بلا توصيل (self_approval_test.dart).
import 'package:flutter_test/flutter_test.dart';

import '../scenarios/scenario_world.dart';
import '../support/self_approval_fixtures.dart';

void main() {
  late ScenarioWorld w;
  late int product;
  late int creator;
  late int admin;

  setUp(() async {
    w = await ScenarioWorld.create();
    product = await w.addProduct('SA1', stock: 10);
    creator = await mkPlainUser(w, 'creator');
    admin = await mkSystemAdmin(w, 'admin');
  });
  tearDown(() => w.dispose());

  Future<int> orderBy(int? user) => w.db.createSalesOrder(
        warehouseId: w.warehouseId,
        orderDate: DateTime.now(),
        userId: user,
        items: [
          SalesOrderItemsCompanion.insert(
              orderId: 0, productId: product, quantity: 1, unitPrice: 100, total: 100),
        ],
      );

  Future<SalesOrderData> row(int id) async => (await w.db.getSalesOrderById(id))!;

  test('001 createSalesOrder يحفظ المنشئ؛ وبلا userId يبقى null', () async {
    expect((await row(await orderBy(creator))).userId, creator);
    expect((await row(await orderBy(null))).userId, isNull);
  });

  test('002 المنشئ (غير مدير) يعتمد طلبه بصلاحيته ⇒ مقبول ويُختم approved_by (كان: يُرفض)', () async {
    final so = await orderBy(creator);
    await w.db.updateSalesOrderStatus(so, 'confirmed', userId: creator);
    final r = await row(so);
    expect(r.status, 'confirmed');
    expect(r.approvedBy, creator);
  });

  test('003 مدير النظام يعتمد طلبه بلا سبب ⇒ مقبول (كان: يُرفض) ولا سجل استثناء', () async {
    final so = await orderBy(admin);
    await w.db.updateSalesOrderStatus(so, 'confirmed', userId: admin);
    expect((await row(so)).status, 'confirmed');
    final logs = await w.db.getFieldHistory(
        entityType: 'sales_order', entityId: so, fieldKey: 'self_approval');
    expect(logs, isEmpty);
  });

  test('004 إعادة اعتماد ملغى من منشئه مقبولة أيضاً', () async {
    final so = await orderBy(creator);
    await w.db.updateSalesOrderStatus(so, 'cancelled', reason: 'س', userId: creator);
    await w.db.updateSalesOrderStatus(so, 'confirmed', userId: creator);
    expect((await row(so)).status, 'confirmed');
  });
}
