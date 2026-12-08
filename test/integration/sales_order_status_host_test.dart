// تحقّق الانتقال على المضيف (مراجعة خارجية §2-ح، الملحق أ-2): PUT
// /api/sales-orders/<id>/status يتحقّق من الحالة (400/404/409) والصلاحية (403).
// وبقرار الشركة 24/11/2026 (ب-1) **لا حجز**: الاعتماد والإلغاء يكتبان الحالة فقط
// ولا يمسّان المخزون ولا القيود، والتحقق من الكمية عند الفاتورة. أرقام بثلاث خانات.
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
            body: jsonEncode({
              'status': status,
              // P3-ج2: الإلغاءُ بسببٍ إلزامي على الخادم (أ-9) وبصلاحية الإلغاء.
              if (status == 'cancelled') 'reason': 'سبب اختبار',
            }),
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

    test('(6) confirmed لا يحجز ولا يمسّ المخزون؛ cancelled بعده لا يغيّر شيئاً',
        () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      await w.grant('sales_orders_cancel');
      final p = await w.addProduct('H2', stock: 10);
      final so = await newOrder(p, 6);
      final movements = await w.db
          .customSelect('select count(*) c from stock_movements')
          .getSingle();
      final entries = await w.db
          .customSelect('select count(*) c from journal_entries')
          .getSingle();

      final r = await put(so, 'confirmed');
      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(await statusOf(so), 'confirmed');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));

      final c = await put(so, 'cancelled');
      expect(c.statusCode, 200, reason: await c.readAsString());
      expect(await statusOf(so), 'cancelled');
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      expect(
          (await w.db.customSelect('select count(*) c from stock_movements').getSingle())
              .data['c'],
          movements.data['c']);
      expect(
          (await w.db.customSelect('select count(*) c from journal_entries').getSingle())
              .data['c'],
          entries.data['c']);
    });

    test('(6) كمية أكبر من المتاح (6.000 من 5.000) ⇒ يُعتمد 200 بلا حجز', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H3', stock: 5);
      final so = await newOrder(p, 6);

      final r = await put(so, 'confirmed');

      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(await statusOf(so), 'confirmed');
      expect(await bal(p), (qty: '5.000', reserved: '0.000'));
    });

    test('(6) طلبان معتمدان 7.000 + 4.000 على 10.000 ⇒ كلاهما 200 (لا حجز فوق المتاح)',
        () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H4', stock: 10);
      final a = await newOrder(p, 7);
      final b = await newOrder(p, 4);
      expect((await put(a, 'confirmed')).statusCode, 200);

      final r = await put(b, 'confirmed');

      expect(r.statusCode, 200, reason: await r.readAsString());
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
    });

    test('(7) اعتماد ثم إلغاء ثم اعتماد مرتين ⇒ لا أثر على المخزون', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      await w.grant('sales_orders_cancel');
      final p = await w.addProduct('H5', stock: 10);
      final so = await newOrder(p, 1.4);

      expect((await put(so, 'confirmed')).statusCode, 200);
      expect((await put(so, 'cancelled')).statusCode, 200);
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
      expect((await put(so, 'confirmed')).statusCode, 200);
      expect((await put(so, 'confirmed')).statusCode, 200);
      expect(await bal(p), (qty: '10.000', reserved: '0.000'));
    });
    test('انتقال غير مسموح (من مفوتر) ⇒ 409 بلا أثر', () async {
      await w.grant(kExpectedSalesOrderApprovePermission);
      final p = await w.addProduct('H6', stock: 10);
      final so = await newOrder(p, 6);
      await w.db.updateSalesOrderStatus(so, 'confirmed'); // P3-ج3: التحويل الكلي يشترط الاعتماد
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
