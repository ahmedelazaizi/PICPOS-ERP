// P3-ج2 (schema 201 §5/§6، الملحق أ-9): مسارات التحويل الجزئي والإلغاء بسبب
// والمتابعة التجارية على المضيف عبر HTTP حقيقي (shelf_io + ApiHandler.buildRouter())،
// والصلاحياتُ **بفرع المستند**، وتحقّقُ الحذف المادي وسقفُ الائتمان عند الاعتماد.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../scenarios/scenario_world.dart';

const _codes = [
  'sales_orders_convert',
  'sales_orders_cancel',
  'sales_orders_approve',
  'sales_delete',
  'quotes_manage',
];

void main() {
  late ScenarioWorld w;
  late AppDatabase db;
  late HttpServer server;
  late HttpClient client;
  late int b1;
  late int b2;
  late int prod;
  late int cust;

  Future<int> mkUser(String name) async {
    final role = (await db.getAllRoles()).firstWhere((r) => r.name == 'كاشير').id;
    final u = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'usr_$name', passwordHash: 'x', displayName: name, roleId: Value(role)));
    await db.setUserBranchAccess(u, [b1, b2]);
    return u;
  }

  Future<void> grant(int user, String code, String effect, int branch) =>
      db.into(db.userBranchPermissions).insert(UserBranchPermissionsCompanion.insert(
          userId: user,
          permissionCode: code,
          branchId: Value(branch),
          effect: Value(effect)));

  Future<int> mkOperator(String name, {String? denied, int? deniedAt}) async {
    final u = await mkUser(name);
    for (final c in _codes) {
      await grant(u, c, 'allow', 0);
    }
    if (denied != null) await grant(u, denied, 'deny', deniedAt!);
    return u;
  }

  setUp(() async {
    StockShortagePolicyService.resetCacheForTest();
    w = await ScenarioWorld.create();
    db = w.db;
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    prod = await w.addProduct('Q', price: 100, cost: 60, stock: 500);
    cust = await w.addCustomer('عميل');
    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      final uid = int.parse(request.headers['x-test-user']!);
      final dev = request.headers['x-test-device-branch'];
      return router.call(request.change(context: {
        ApiUserCtx.userIdKey: uid,
        if (dev != null) 'lanDeviceBranchId': int.parse(dev),
      }));
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    StockShortagePolicyService.resetCacheForTest();
    await w.dispose();
  });

  Future<(int, Map<String, dynamic>)> call(String method, String path, int user,
      {Object? body, int? deviceBranch}) async {
    final req = await client.openUrl(method, Uri.http('127.0.0.1:${server.port}', path));
    req.headers.set('x-test-user', '$user');
    if (deviceBranch != null) req.headers.set('x-test-device-branch', '$deviceBranch');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(json.encode(body)));
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Map<String, dynamic> j = {};
    try {
      final d = json.decode(text);
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    return (res.statusCode, j);
  }

  /// طلب بكمية [qty] في الفرع [branch]؛ (معرّف الطلب، معرّف السطر).
  Future<(int, int)> orderIn(int branch, double qty,
      {String status = 'confirmed', int? customer}) async {
    final id = await db.createSalesOrder(
      customerId: customer ?? cust,
      warehouseId: w.warehouseId,
      orderDate: DateTime.now(),
      userId: w.userId,
      items: [
        SalesOrderItemsCompanion.insert(
            orderId: 0, productId: prod, quantity: qty, unitPrice: 100, total: qty * 100),
      ],
    );
    if (status != 'draft') await db.updateSalesOrderStatus(id, status);
    await db.customStatement('UPDATE sales_orders SET branch_id=$branch WHERE id=$id');
    return (id, (await db.getSalesOrderItems(id)).first.id);
  }

  Future<(int, int)> quotationIn(int branch, double qty, {String status = 'approved'}) async {
    final id = await db.insertQuotation(
      QuotationsCompanion.insert(
        quotationNumber: 'QUOT-${DateTime.now().microsecondsSinceEpoch}',
        warehouseId: w.warehouseId,
        userId: w.userId,
        quotationDate: DateTime.now(),
        customerId: Value(cust),
        total: Value(qty * 100),
        subtotal: Value(qty * 100),
        status: Value(status),
        branchId: Value(branch),
      ),
      [
        QuotationItemsCompanion.insert(
            quotationId: 0, productId: prod, quantity: qty, unitPrice: 100, total: qty * 100),
      ],
    );
    return (id, (await db.getQuotationItems(id)).first.id);
  }

  test('001 تحويل طلب جزئياً عبر HTTP: 200 بالفاتورة، والتجاوز 409 already_converted', () async {
    final op = await mkOperator('a');
    final (so, item) = await orderIn(b1, 10);
    final (s1, j1) = await call('POST', '/api/sales-orders/$so/convert', op, body: {
      'lines': [
        {'itemId': item, 'qty': 4}
      ]
    });
    expect(s1, 200, reason: '$j1');
    expect(j1['status'], 'confirmed');
    expect((await db.getSalesInvoiceById(j1['invoiceId'] as int))!.salesOrderId, so);
    final (s2, j2) = await call('POST', '/api/sales-orders/$so/convert', op, body: {
      'lines': [
        {'itemId': item, 'qty': 7}
      ]
    });
    expect(s2, 409);
    expect(j2['code'], 'already_converted');
    final (s3, j3) = await call('POST', '/api/sales-orders/$so/convert', op, body: {
      'lines': [
        {'itemId': item, 'qty': 6}
      ]
    });
    expect(s3, 200);
    expect(j3['status'], 'delivered');
  });

  test('002 الصلاحية بفرع المستند: المنع الفردي في فرع الطلب 403 وفي فرع آخر 200 رغم فرع الجهاز',
      () async {
    final op = await mkOperator('b', denied: 'sales_orders_convert', deniedAt: b1);
    final (so1, i1) = await orderIn(b1, 5);
    final (so2, i2) = await orderIn(b2, 5);
    final (s1, _) = await call('POST', '/api/sales-orders/$so1/convert', op,
        deviceBranch: b2,
        body: {
          'lines': [
            {'itemId': i1, 'qty': 1}
          ]
        });
    expect(s1, 403);
    final (s2, j2) = await call('POST', '/api/sales-orders/$so2/convert', op,
        deviceBranch: b1,
        body: {
          'lines': [
            {'itemId': i2, 'qty': 1}
          ]
        });
    expect(s2, 200, reason: '$j2');
    final (s3, _) = await call('POST', '/api/sales-orders/$so1/cancel', op,
        deviceBranch: b2, body: {'reason': 'x'});
    expect(s3, 200, reason: 'الإلغاء غير ممنوع');
  });

  test('003 إلغاء الطلب: السبب إلزامي 400؛ المفوترُ كلياً 409؛ الجزئي يُلغى جزؤه', () async {
    final op = await mkOperator('c');
    final (so, item) = await orderIn(b1, 10);
    final (s0, j0) =
        await call('POST', '/api/sales-orders/$so/cancel', op, body: {'reason': '  '});
    expect(s0, 400);
    expect(j0['code'], 'cancel_reason_required');
    await call('POST', '/api/sales-orders/$so/convert', op, body: {
      'lines': [
        {'itemId': item, 'qty': 3}
      ]
    });
    final (s1, _) =
        await call('POST', '/api/sales-orders/$so/cancel', op, body: {'reason': 'اكتفاء'});
    expect(s1, 200);
    final o = (await db.getSalesOrderById(so))!;
    expect(o.status, 'cancelled');
    expect(o.cancelReason, 'اكتفاء');
    expect(o.cancelledBy, op);
    expect((await db.getSalesOrderItems(so)).single.invoicedQty, 3);

    final (full, _) = await orderIn(b1, 2);
    await db.convertSOToInvoice(full);
    final (s2, _) =
        await call('POST', '/api/sales-orders/$full/cancel', op, body: {'reason': 'x'});
    expect(s2, 409);
  });

  test('004 المسار القديم PUT /status بـcancelled: بلا سبب 400، وبسبب 200 ويكتب cancelled_by',
      () async {
    final op = await mkOperator('d');
    final (so, _) = await orderIn(b1, 2);
    final (s0, j0) = await call('PUT', '/api/sales-orders/$so/status', op,
        body: {'status': 'cancelled'});
    expect(s0, 400);
    expect(j0['code'], 'cancel_reason_required');
    final (s1, _) = await call('PUT', '/api/sales-orders/$so/status', op,
        body: {'status': 'cancelled', 'reason': 'سبب'});
    expect(s1, 200);
    expect((await db.getSalesOrderById(so))!.cancelledBy, op);
  });

  test('005 الحذف المادي: المعتمد والمرسل 409؛ المسودة المشتقة من عرض تُخفّض converted_qty',
      () async {
    final op = await mkOperator('e');
    final (conf, _) = await orderIn(b1, 2);
    expect((await call('DELETE', '/api/sales-orders/$conf', op)).$1, 409);
    final (sent, _) = await orderIn(b1, 2, status: 'sent');
    expect((await call('DELETE', '/api/sales-orders/$sent', op)).$1, 409);
    expect(await db.getSalesOrderById(conf), isNotNull);

    final (q, qi) = await quotationIn(b1, 10);
    final (s1, j1) = await call('POST', '/api/quotations/$q/convert-to-order', op, body: {
      'lines': [
        {'itemId': qi, 'qty': 10}
      ]
    });
    expect(s1, 201, reason: '$j1');
    expect((await db.getQuotationById(q))!.status, 'converted');
    final orderId = j1['orderId'] as int;
    expect((await call('DELETE', '/api/sales-orders/$orderId', op)).$1, 200);
    expect(await db.getSalesOrderById(orderId), isNull);
    expect((await db.getQuotationItems(q)).single.convertedQty, 0);
    expect((await db.getQuotationById(q))!.status, 'approved');
  });

  test('006 العرض: تحويل جزئي/إلغاء بسبب/متابعة بفرع المستند و409/400/403', () async {
    final op = await mkOperator('f', denied: 'quotes_manage', deniedAt: b1);
    final (q1, i1) = await quotationIn(b1, 10);
    expect(
        (await call('POST', '/api/quotations/$q1/convert-to-order', op, body: {
          'lines': [
            {'itemId': i1, 'qty': 1}
          ]
        }))
            .$1,
        403);
    expect(
        (await call('PUT', '/api/quotations/$q1/followup', op,
                body: {'followupStatus': 'sent'}))
            .$1,
        403);
    final (q2, i2) = await quotationIn(b2, 10);
    final (s1, _) = await call('POST', '/api/quotations/$q2/convert-to-order', op,
        deviceBranch: b1,
        body: {
          'lines': [
            {'itemId': i2, 'qty': 4}
          ]
        });
    expect(s1, 201);
    final (s2, j2) = await call('POST', '/api/quotations/$q2/convert-to-order', op, body: {
      'lines': [
        {'itemId': i2, 'qty': 7}
      ]
    });
    expect(s2, 409);
    expect(j2['code'], 'already_converted');
    final (s3, _) = await call('PUT', '/api/quotations/$q2/followup', op,
        body: {'followupStatus': 'accepted'});
    expect(s3, 200);
    expect(
        (await call('PUT', '/api/quotations/$q2/followup', op,
                body: {'followupStatus': 'zzz'}))
            .$1,
        400);
    expect((await db.getQuotationById(q2))!.followupStatus, 'accepted');
    expect((await call('POST', '/api/quotations/$q2/cancel', op, body: {})).$1, 400);
    expect(
        (await call('POST', '/api/quotations/$q2/cancel', op, body: {'reason': 'ألغي'})).$1,
        200);
    expect((await db.getQuotationById(q2))!.status, 'cancelled');
    // الملغى لا يُحوَّل.
    expect(
        (await call('POST', '/api/quotations/$q2/convert-to-order', op, body: {
          'lines': [
            {'itemId': i2, 'qty': 1}
          ]
        }))
            .$1,
        409);
  });

  test('007 قرار الشركة م9/ق-ش1: الاعتماد على المضيف لا يفحص السقف؛ والفحص عند ترحيل الفاتورة قائم', () async {
    final op = await mkOperator('g');
    // السقفُ يُضبط بعد إنشاء الطلبات (createSalesOrder يفحصه عند الإنشاء أصلاً).
    final limited = await db.insertParty(
        PartiesCompanion.insert(name: 'عميل بسقف', isCustomer: const Value(true)));
    final (big, _) = await orderIn(b1, 15, status: 'draft', customer: limited); // 1500
    final (a, _) = await orderIn(b1, 6, status: 'draft', customer: limited);
    await db.customStatement('UPDATE parties SET credit_limit = 1000 WHERE id = $limited');
    // (كان: 409 credit_limit_exceeded عند اعتماد 1500 > 1000) الآن يمرّ بلا فحص سقف.
    final (s1, j1) = await call('PUT', '/api/sales-orders/$big/status', op,
        body: {'status': 'confirmed'});
    expect(s1, 200, reason: '$j1');
    expect((await db.getSalesOrderById(big))!.status, 'confirmed');
    expect((await call('PUT', '/api/sales-orders/$a/status', op, body: {'status': 'confirmed'})).$1, 200);
    expect((await db.getSalesOrderById(a))!.approvedBy, op);
    // فحصُ السقف عند ترحيل الفاتورة (التحويل) لا يزال قائماً: 1500 > 1000 ⇒ 409.
    final (s2, j2) = await call('POST', '/api/sales-orders/$big/convert', op, body: {});
    expect(s2, 409, reason: '$j2');
    expect(j2['code'], 'credit_limit_exceeded');
    expect((await db.getSalesOrderById(big))!.status, 'confirmed');
  });
  test('008 P3-ج3: POST /convert (كلّي بلا lines) يشترط الاعتماد أصلاً — لا تغيير بقرار الكلّي', () async {
    final op = await mkOperator('h');
    final (draft, _) = await orderIn(b1, 5, status: 'draft');
    final (s0, _) = await call('POST', '/api/sales-orders/$draft/convert', op, body: {});
    expect(s0, isNot(200), reason: 'المسودة تُرفض على المضيف');
    expect((await db.getSalesOrderById(draft))!.status, 'draft');
    expect(
        (await db.customSelect('SELECT COUNT(*) c FROM sales_invoices').getSingle())
            .data['c'],
        0);
    final (ok, _) = await orderIn(b1, 5);
    final (s1, j1) = await call('POST', '/api/sales-orders/$ok/convert', op, body: {});
    expect(s1, 200, reason: '$j1');
    expect(j1['status'], 'delivered');
  });
}
