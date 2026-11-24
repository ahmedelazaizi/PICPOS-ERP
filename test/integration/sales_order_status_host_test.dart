// ثغرة «الخادم يعتمد طلب البيع بلا حجز» (مراجعة Fable §2-ح، الملحق أ-2):
// `PUT /api/sales-orders/<id>/status` كان يكتب الحالة فقط. الآن الانتقال إلى
// confirmed يحجز المخزون على المضيف بمسار الواجهة المحلية نفسه
// (`updateSalesOrderStatus`)، والخروج منه يحرّر، والرفض عند عدم كفاية المتاح،
// والصلاحية 403 لمن لا يملكها. أرقام بثلاث خانات.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

import '../scenarios/scenario_world.dart';
import '../support/sales_order_approve_permission.dart';

void main() {
  late ScenarioWorld w;
  late ApiDataHandler handler;
  late int customer;

  setUp(() async {
    w = await ScenarioWorld.create();
    handler = ApiDataHandler(w.db, {});
    customer = await w.addCustomer('عميل مضيف');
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

  Future<Response> put(int id, String status, {int? user}) =>
      handler.putSalesOrderStatus(
        Request('PUT', Uri.parse('http://localhost/api/sales-orders/$id/status'),
            body: jsonEncode({'status': status}),
            headers: {'Content-Type': 'application/json'},
            context: {ApiUserCtx.userIdKey: user ?? w.userId}),
        '$id',
      );

  Future<({String qty, String reserved})> bal(int product) async {
    final b = await (w.db.select(w.db.inventoryBalances)
          ..where((t) =>
              t.productId.equals(product) &
              t.warehouseId.equals(w.warehouseId)))
        .getSingle();
    return (
      qty: b.quantity.toStringAsFixed(3),
      reserved: b.reservedQuantity.toStringAsFixed(3),
    );
  }

  Future<String> statusOf(int id) async =>
      (await w.db.getSalesOrderById(id))!.status;

  group('PUT /api/sales-orders/<id>/status على المضيف', () {
    test('(6) بلا الصلاحية المطلوبة ⇒ 403 والحالة والحجز كما كانا', () async {
      final p = await w.addProduct('H1', stock: 10);
      final so = await newOrder(p, 6);

      final r = await put(so, 'confirmed');

      expect(r.statusCode, 403);
      expect(await statusOf(so), 'draft');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
    });

    test('(6) confirmed يحجز فعلاً؛ cancelled بعده يحرّر', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H2', stock: 10);
      final so = await newOrder(p, 6);

      final r = await put(so, 'confirmed');
      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(await statusOf(so), 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '6.000'));

      final c = await put(so, 'cancelled');
      expect(c.statusCode, 200, reason: await c.readAsString());
      expect(await statusOf(so), 'cancelled');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
    });

    test('(6) كمية غير كافية ⇒ يُرفض 409 ولا يُعتمد ولا يُحجز', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H3', stock: 5);
      final so = await newOrder(p, 6);

      final r = await put(so, 'confirmed');

      expect(r.statusCode, 409);
      expect(await r.readAsString(), contains('الكمية المتاحة'));
      expect(await statusOf(so), 'draft');
      expect(await bal(p), (qty: '5.000', reserved: '0.000'));
    });

    test('(6) المتاح يطرح حجز طلب آخر (القاعدة القائمة: لا حجز فوق المتاح)',
        () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H4', stock: 10);
      final a = await newOrder(p, 7);
      final b = await newOrder(p, 4);
      expect((await put(a, 'confirmed')).statusCode, 200);

      final r = await put(b, 'confirmed');

      expect(r.statusCode, 409);
      expect(await bal(p), (qty: '10.000', reserved: '7.000'));
    });

    test('(7) اعتماد ثم إلغاء ثم اعتماد ⇒ لا حجز مضاعف؛ وتكرار الاعتماد بلا أثر',
        () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H5', stock: 10);
      final so = await newOrder(p, 1.4);

      expect((await put(so, 'confirmed')).statusCode, 200);
      expect((await put(so, 'cancelled')).statusCode, 200);
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      expect((await put(so, 'confirmed')).statusCode, 200);
      expect((await put(so, 'confirmed')).statusCode, 200);
      expect(await bal(p), (qty: '10.000', reserved: '1.400'));
    });

    test('انتقال غير مسموح (من مفوتر) ⇒ 409 بلا أثر', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H6', stock: 10);
      final so = await newOrder(p, 6);
      await w.db.convertSOToInvoice(so);

      final r = await put(so, 'confirmed');

      expect(r.statusCode, 409);
      expect(await statusOf(so), 'delivered');
      expect(await bal(p), (qty: '4.000', reserved: '0.000'));
    });

    test('طلب غير موجود ⇒ 404', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      expect((await put(9999, 'confirmed')).statusCode, 404);
    });

    test('حالة غير معروفة أو بلا حالة ⇒ 400', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H7', stock: 10);
      final so = await newOrder(p, 1);
      expect((await put(so, 'bogus')).statusCode, 400);
      final r = await handler.putSalesOrderStatus(
        Request('PUT', Uri.parse('http://localhost/x'),
            body: '{}', context: {ApiUserCtx.userIdKey: w.userId}),
        '$so',
      );
      expect(r.statusCode, 400);
    });
  });
}
