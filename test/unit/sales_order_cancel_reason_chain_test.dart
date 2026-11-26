// DEFECT-125 + الإلغاء الموحَّد (P3-ج2 تصحيح): السبب الإلزامي يمرّ من المستودع إلى
// الـDAO إلى الممرّ (وضع العميل) إلى حمولة `PUT /api/sales-orders/<id>/status`،
// وبلا سبب يُرفض برسالة عربية واضحة **على العميل قبل أي إرسال**.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/sync_interceptor.dart';
import 'package:picpos_erp/data/repositories/drift_sales_orders_repository.dart';
import 'package:picpos_erp/services/server_proxy.dart';

import '../scenarios/scenario_world.dart';

/// عميل شبكة: يسجّل ما يُرسَل إلى المضيف؛ وأي استدعاء آخر يفشل الاختبار.
class _RecordingClient implements SyncInterceptor {
  final sent = <({int id, String status, String? reason})>[];

  @override
  bool get isClientModeImpl => true;

  @override
  Future<bool> updateSalesOrderStatus(int id, String status, {String? reason}) async {
    sent.add((id: id, status: status, reason: reason));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late ScenarioWorld w;
  late int product;
  late int customer;

  setUp(() async {
    SyncInterceptor.instance = null;
    w = await ScenarioWorld.create();
    product = await w.addProduct('CR1', price: 100, cost: 60, stock: 50);
    customer = await w.addCustomer('عميل');
  });
  tearDown(() async {
    SyncInterceptor.instance = null;
    await w.dispose();
  });

  Future<int> confirmedOrder() async {
    final id = await w.db.createSalesOrder(
      customerId: customer,
      warehouseId: w.warehouseId,
      orderDate: DateTime.now(),
      userId: w.userId,
      items: [
        SalesOrderItemsCompanion.insert(
            orderId: 0, productId: product, quantity: 2, unitPrice: 100, total: 200),
      ],
    );
    await w.db.updateSalesOrderStatus(id, 'confirmed');
    return id;
  }

  test('001 عميل شبكة: الإلغاء بسبب يصل الممرّ بالسبب ويُكتب cancel_reason محلياً', () async {
    final so = await confirmedOrder();
    final client = _RecordingClient();
    SyncInterceptor.instance = client;
    final repo = DriftSalesOrdersRepository(w.db);

    await repo.updateSalesOrderStatus(so, 'cancelled', reason: 'العميل ألغى', userId: w.userId);

    expect(client.sent, hasLength(1));
    expect(client.sent.single.status, 'cancelled');
    expect(client.sent.single.reason, 'العميل ألغى');
    final o = (await w.db.getSalesOrderById(so))!;
    expect(o.status, 'cancelled');
    expect(o.cancelReason, 'العميل ألغى');
    expect(o.cancelledBy, w.userId);
    expect(o.cancelledAt, isNotNull);
  });

  test('002 عميل شبكة بلا سبب: رسالة عربية واضحة قبل الإرسال ولا أثر محلي', () async {
    final so = await confirmedOrder();
    final client = _RecordingClient();
    SyncInterceptor.instance = client;
    final repo = DriftSalesOrdersRepository(w.db);

    for (final bad in <String?>[null, '', '   ']) {
      await expectLater(
        repo.updateSalesOrderStatus(so, 'cancelled', reason: bad),
        throwsA(predicate((e) => e.toString().contains('سبب الإلغاء إلزامي'))),
      );
    }
    expect(client.sent, isEmpty, reason: 'لا إرسال إلى المضيف');
    expect((await w.db.getSalesOrderById(so))!.status, 'confirmed');
  });

  test('003 الـDAO المحلي: الإلغاء عبر updateSalesOrderStatus يشترط السبب ويوجّه إلى cancelSalesOrder', () async {
    final so = await confirmedOrder();
    await expectLater(w.db.updateSalesOrderStatus(so, 'cancelled'), throwsException);
    expect((await w.db.getSalesOrderById(so))!.status, 'confirmed');
    await w.db.updateSalesOrderStatus(so, 'cancelled', reason: 'سبب', userId: w.userId);
    final o = (await w.db.getSalesOrderById(so))!;
    expect((o.status, o.cancelReason, o.cancelledBy), ('cancelled', 'سبب', w.userId));
  });

  test('004 المفوترُ كلياً لا يُلغى حتى بسبب', () async {
    final so = await confirmedOrder();
    await w.db.convertSOToInvoice(so);
    await expectLater(
        w.db.updateSalesOrderStatus(so, 'cancelled', reason: 'x'), throwsException);
  });

  test('005 حمولة الوكيل: cancelled تحمل reason، وغيرها لا', () {
    expect(ServerProxyTradingWrites.salesOrderStatusBody('cancelled', 'سبب'),
        {'status': 'cancelled', 'reason': 'سبب'});
    expect(ServerProxyTradingWrites.salesOrderStatusBody('confirmed', null), {'status': 'confirmed'});
    expect(ServerProxyTradingWrites.salesOrderStatusBody('confirmed', 'ignored'), {'status': 'confirmed'});
  });
}
