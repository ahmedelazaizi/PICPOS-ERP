// قرار الشركة م-14: الاعتماد الذاتي لا يُمنع ما دام محرك الموافقات معطَّلاً؛ والمضيف
// يطلب `sales_orders_approve` فقط. (حُوِّلت اختبارات المنع بتعليمات القائد.) وقرار م9/ق-ش1:
// الاعتماد لا يفحص السقف الائتماني. و`POST /api/sales-orders` يختم المنشئ من الجلسة.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

import '../scenarios/scenario_world.dart';
import '../support/sales_order_approve_permission.dart';
import '../support/self_approval_fixtures.dart';

void main() {
  late ScenarioWorld w;
  late ApiDataHandler handler;
  late int product;
  late int creator;
  late int other;
  late int admin;

  setUp(() async {
    w = await ScenarioWorld.create();
    handler = ApiDataHandler(w.db, {});
    product = await w.addProduct('SH1', stock: 10);
    creator = await mkPlainUser(w, 'creator');
    other = await mkPlainUser(w, 'other');
    admin = await mkSystemAdmin(w, 'admin');
    for (final u in [creator, other]) {
      await w.grant(kExpectedSalesOrderApprovePermission, forUser: u);
    }
  });
  tearDown(() => w.dispose());

  Future<int> orderBy(int? user, {int? customer}) => w.db.createSalesOrder(
        customerId: customer,
        warehouseId: w.warehouseId,
        orderDate: DateTime.now(),
        userId: user,
        items: [
          SalesOrderItemsCompanion.insert(
              orderId: 0, productId: product, quantity: 1, unitPrice: 100, total: 100),
        ],
      );

  Future<(int, Map<String, dynamic>)> put(int id, int user, Map<String, dynamic> body) async {
    final r = await handler.putSalesOrderStatus(
      Request('PUT', Uri.parse('http://localhost/api/sales-orders/$id/status'),
          body: jsonEncode(body),
          headers: {'Content-Type': 'application/json'},
          context: {ApiUserCtx.userIdKey: user}),
      '$id',
    );
    return (r.statusCode, jsonDecode(await r.readAsString()) as Map<String, dynamic>);
  }

  Future<String> statusOf(int id) async => (await w.db.getSalesOrderById(id))!.status;

  test('001 المنشئ بالصلاحية يعتمد طلبه ⇒ 200 (كان: 403 self_approval_forbidden)', () async {
    final so = await orderBy(creator);
    final (s, j) = await put(so, creator, {'status': 'confirmed'});
    expect(s, 200, reason: '$j');
    expect(await statusOf(so), 'confirmed');
    expect((await w.db.getSalesOrderById(so))!.approvedBy, creator);
  });

  test('002 مدير النظام المنشئ بلا سبب ⇒ 200 (كان: 409)', () async {
    final so = await orderBy(admin);
    final (s, j) = await put(so, admin, {'status': 'confirmed'});
    expect(s, 200, reason: '$j');
    expect(await statusOf(so), 'confirmed');
  });

  test('003 المنشئ بلا صلاحية الاعتماد يبقى 403 (الصلاحية هي الحارس)', () async {
    final noPerm = await mkPlainUser(w, 'noperm');
    final so = await orderBy(noPerm);
    final (s, _) = await put(so, noPerm, {'status': 'confirmed'});
    expect(s, 403);
    expect(await statusOf(so), 'draft');
  });

  test('004 مستخدم آخر بالصلاحية يعتمد طلب غيره ⇒ 200', () async {
    final so = await orderBy(creator);
    final (s, j) = await put(so, other, {'status': 'confirmed'});
    expect(s, 200, reason: '$j');
    expect((await w.db.getSalesOrderById(so))!.approvedBy, other);
  });

  test('005 م9/ق-ش1: اعتماد طلب يتجاوز سقف العميل ⇒ 200 بلا فحص سقف (كان: 409 credit_limit_exceeded)', () async {
    final cust = await w.addCustomer('عميل بسقف');
    final so = await orderBy(other, customer: cust);
    await w.db.customStatement('UPDATE parties SET credit_limit = 1 WHERE id = $cust');
    await w.db.customStatement('UPDATE sales_orders SET total = 500 WHERE id = $so');
    final (s, j) = await put(so, creator, {'status': 'confirmed'});
    expect(s, 200, reason: '$j');
    expect(await statusOf(so), 'confirmed');
  });

  test('006 POST /api/sales-orders يختم user_id من الجلسة لا من الجسم', () async {
    await w.grant('sales_create', forUser: other);
    final r = await handler.postSalesOrder(Request(
      'POST',
      Uri.parse('http://localhost/api/sales-orders'),
      body: jsonEncode({
        'warehouseId': w.warehouseId,
        'orderDate': DateTime.now().toIso8601String(),
        'subtotal': 100,
        'total': 100,
        'userId': creator, // ادّعاء جسم: يُهمَل
        'items': [
          {'productId': product, 'quantity': 1, 'unitPrice': 100, 'total': 100},
        ],
      }),
      headers: {'Content-Type': 'application/json'},
      context: {ApiUserCtx.userIdKey: other},
    ));
    final body = await r.readAsString();
    expect(r.statusCode, 200, reason: body);
    final id = (jsonDecode(body) as Map)['id'] as int;
    expect((await w.db.getSalesOrderById(id))!.userId, other);
  });
}
