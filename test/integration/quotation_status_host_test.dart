// P5-أ (خ-11): PUT /api/quotations/<id>/status على المضيف عبر HTTP حقيقي
// (shelf_io + ApiHandler.buildRouter()). قبل P5-أ كان يكتب أيّ حالة بـsales_edit
// وحدها ويقبل convertedToInvoiceId اعتباطياً. أرقام بثلاث خانات.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/quotations/quotation_conversion_service.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../scenarios/scenario_world.dart';

void main() {
  late ScenarioWorld w;
  late AppDatabase db;
  late HttpServer server;
  late HttpClient client;
  late int editor; // sales_edit بلا quotes_manage
  late int manager; // sales_edit + quotes_manage
  late int author; // sales_create + sales_edit بلا quotes_manage
  late int prod;
  late int cust;
  late int b1;

  Future<int> mkUser(String name, List<String> codes) async {
    final role = (await db.getAllRoles()).firstWhere((r) => r.name == 'كاشير').id;
    final u = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'qs_$name', passwordHash: 'x', displayName: name, roleId: Value(role)));
    await db.setUserBranchAccess(u, [b1]);
    for (final c in codes) {
      await db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: u, permissionCode: c, branchId: const Value(0), effect: const Value('allow')));
    }
    return u;
  }

  setUp(() async {
    w = await ScenarioWorld.create();
    db = w.db;
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    // S-TAX-2: zero-tax fixture (the lines state taxRate 0; not a tax test).
    await db.setSetting('pos_default_tax_rate', '0');
    prod = await w.addProduct('QS', price: 100, cost: 60, stock: 500);
    cust = await w.addCustomer('عميل');
    editor = await mkUser('editor', ['sales_edit']);
    manager = await mkUser('manager', ['sales_edit', 'quotes_manage']);
    author = await mkUser('author', ['sales_create', 'sales_edit']);
    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      final uid = int.parse(request.headers['x-test-user']!);
      return router.call(request.change(context: {ApiUserCtx.userIdKey: uid}));
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await w.dispose();
  });

  Future<(int, Map<String, dynamic>)> put(int qid, int user, Map<String, dynamic> body) async {
    final req = await client.openUrl(
        'PUT', Uri.http('127.0.0.1:${server.port}', '/api/quotations/$qid/status'));
    req.headers.set('x-test-user', '$user');
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(json.encode(body)));
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Map<String, dynamic> j = {};
    try {
      final d = json.decode(text);
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    return (res.statusCode, j);
  }

  Future<int> quotation({String status = 'draft'}) => db.insertQuotation(
        QuotationsCompanion.insert(
          quotationNumber: 'QS-${DateTime.now().microsecondsSinceEpoch}',
          warehouseId: w.warehouseId,
          userId: w.userId,
          quotationDate: DateTime.now(),
          customerId: Value(cust),
          total: const Value(100),
          subtotal: const Value(100),
          status: Value(status),
          branchId: Value(b1),
        ),
        [
          QuotationItemsCompanion.insert(
              quotationId: 0, productId: prod, quantity: 1, unitPrice: 100, total: 100),
        ],
      );

  Future<QuotationData> row(int id) async => (await db.getQuotationById(id))!;

  Future<int> realInvoice() async {
    final r = await w.sell([w.line(prod, 1, 100)]);
    return r.invoiceId!;
  }

  test('001 salesEdit بلا quotes_manage يحاول approved ⇒ 403 والحالة draft والحقل فارغ', () async {
    final q = await quotation();
    final (s, j) = await put(q, editor, {'status': 'approved'});
    expect(s, 403, reason: '$j');
    expect((await row(q)).status, 'draft');
  });

  test('002 مدير بـquotes_manage: draft→approved ⇒ 200', () async {
    final q = await quotation();
    final (s, j) = await put(q, manager, {'status': 'approved'});
    expect(s, 200, reason: '$j');
    expect((await row(q)).status, 'approved');
  });

  test('003 انتقال غير مسموح (approved→draft) ⇒ 409 invalid_transition بالحالتين', () async {
    final q = await quotation(status: 'approved');
    final (s, j) = await put(q, manager, {'status': 'draft'});
    expect(s, 409);
    expect(j['code'], 'invalid_transition');
    expect(j['from'], 'approved');
    expect(j['to'], 'draft');
    expect((await row(q)).status, 'approved');
  });

  test('004 محوَّل لا يعود معتمداً (converted→approved) ⇒ 409', () async {
    final q = await quotation(status: 'converted');
    final (s, j) = await put(q, manager, {'status': 'approved'});
    expect(s, 409, reason: '$j');
    expect(j['code'], 'invalid_transition');
    expect((await row(q)).status, 'converted');
  });

  test('005 converted بلا convertedToInvoiceId ⇒ 400 والحالة كما هي', () async {
    final q = await quotation(status: 'approved');
    final (s, j) = await put(q, editor, {'status': 'converted'});
    expect(s, 400, reason: '$j');
    expect(j['code'], 'converted_invoice_required');
    expect((await row(q)).status, 'approved');
  });

  test('006 converted بفاتورة وهمية (99999) ⇒ 400 invalid_converted_invoice', () async {
    final q = await quotation(status: 'approved');
    final (s, j) = await put(q, editor, {'status': 'converted', 'convertedToInvoiceId': 99999});
    expect(s, 400, reason: '$j');
    expect(j['code'], 'invalid_converted_invoice');
    final r = await row(q);
    expect(r.status, 'approved');
    expect(r.convertedToInvoiceId, isNull);
  });

  test('007 converted بفاتورة ملغاة (محذوفة) ⇒ 400', () async {
    final inv = await realInvoice();
    await db.customStatement('UPDATE sales_invoices SET is_deleted = 1 WHERE id = $inv');
    final q = await quotation(status: 'approved');
    final (s, j) = await put(q, editor, {'status': 'converted', 'convertedToInvoiceId': inv});
    expect(s, 400, reason: '$j');
    expect(j['code'], 'invalid_converted_invoice');
    expect((await row(q)).status, 'approved');
  });

  test('008 convertedToInvoiceId مع حالة غير converted ⇒ 400 converted_link_not_allowed', () async {
    final inv = await realInvoice();
    final q = await quotation();
    final (s, j) = await put(q, manager, {'status': 'approved', 'convertedToInvoiceId': inv});
    expect(s, 400, reason: '$j');
    expect(j['code'], 'converted_link_not_allowed');
    final r = await row(q);
    expect(r.status, 'draft');
    expect(r.convertedToInvoiceId, isNull);
  });

  test('009 عميل 200: approved→converted بفاتورة حقيقية وبـsales_edit وحدها ⇒ 200 ويكتب الرابط', () async {
    final inv = await realInvoice();
    final q = await quotation(status: 'approved');
    final (s, j) = await put(q, editor, {'status': 'converted', 'convertedToInvoiceId': inv});
    expect(s, 200, reason: '$j');
    final r = await row(q);
    expect(r.status, 'converted');
    expect(r.convertedToInvoiceId, inv);
  });

  test('010 عميل 200: draft→converted (التحويل المباشر من مسودة) ⇒ 200', () async {
    final inv = await realInvoice();
    final q = await quotation();
    final (s, j) = await put(q, editor, {'status': 'converted', 'convertedToInvoiceId': inv});
    expect(s, 200, reason: '$j');
    expect((await row(q)).convertedToInvoiceId, inv);
  });

  test('011 إعادة إرسال converted بنفس الفاتورة (إعادة محاولة الطابور) ⇒ 200 بلا تغيير؛ بفاتورة أخرى ⇒ 409', () async {
    final inv = await realInvoice();
    final other = await realInvoice();
    final q = await quotation(status: 'approved');
    expect((await put(q, editor, {'status': 'converted', 'convertedToInvoiceId': inv})).$1, 200);
    final (s2, j2) = await put(q, editor, {'status': 'converted', 'convertedToInvoiceId': inv});
    expect(s2, 200, reason: '$j2');
    final (s3, j3) = await put(q, editor, {'status': 'converted', 'convertedToInvoiceId': other});
    expect(s3, 409, reason: '$j3');
    expect((await row(q)).convertedToInvoiceId, inv);
  });

  test('012 التحويل المباشر القائم عرض ← فاتورة (الخدمة) يعمل ويكتب الحالة والرابط', () async {
    final q = await quotation(status: 'approved');
    final svc = QuotationConversionService(db, w.sales.completeSalesTransaction);
    final r = await svc.convertDirect(
        quotationId: q, userId: w.userId, warehouseId: w.warehouseId);
    expect(r.alreadyConverted, isFalse);
    final x = await row(q);
    expect(x.status, 'converted');
    expect(x.convertedToInvoiceId, r.invoiceId);
  });

  test('013 عرض غير موجود ⇒ 404؛ حالة غير معروفة (expired) ⇒ 400؛ بلا جسم صالح ⇒ 400', () async {
    expect((await put(99999, manager, {'status': 'approved'})).$1, 404);
    final q = await quotation();
    expect((await put(q, manager, {'status': 'expired'})).$1, 400);
    expect((await put(q, manager, {'x': 1})).$1, 400);
    expect((await row(q)).status, 'draft');
  });

  test('014 الإلغاء يبقى كما هو: بلا سبب 400 cancel_reason_required، وبسبب 200 يكتب cancelled_at', () async {
    final q = await quotation();
    final (s1, j1) = await put(q, manager, {'status': 'cancelled'});
    expect(s1, 400, reason: '$j1');
    expect(j1['code'], 'cancel_reason_required');
    final (s2, j2) = await put(q, manager, {'status': 'cancelled', 'reason': 'العميل اعتذر'});
    expect(s2, 200, reason: '$j2');
    final r = await row(q);
    expect(r.status, 'cancelled');
    expect(r.cancelReason, 'العميل اعتذر');
    expect(r.cancelledAt, isNotNull);
  });

  test('015 الإلغاء يتطلب quotes_manage كما كان (editor ⇒ 403)', () async {
    final q = await quotation();
    final (s, _) = await put(q, editor, {'status': 'cancelled', 'reason': 'x'});
    expect(s, 403);
    expect((await row(q)).status, 'draft');
  });

  Future<(int, Map<String, dynamic>)> send(String method, String path, int user, Map<String, dynamic> body) async {
    final req = await client.openUrl(method, Uri.http('127.0.0.1:${server.port}', path));
    req.headers.set('x-test-user', '$user');
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(json.encode(body)));
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Map<String, dynamic> j = {};
    try {
      final d = json.decode(text);
      if (d is Map<String, dynamic>) j = d;
    } catch (_) {}
    return (res.statusCode, j);
  }

  Map<String, dynamic> createBody(String no, {String? status, int? link}) => {
        'quotationNumber': no,
        'warehouseId': w.warehouseId,
        'userId': w.userId,
        'quotationDate': DateTime.now().toIso8601String(),
        'subtotal': 100,
        'total': 100,
        if (status != null) 'status': status,
        if (link != null) 'convertedToInvoiceId': link,
        'items': [
          {'productId': prod, 'quantity': 1, 'unitPrice': 100, 'discount': 0, 'total': 100, 'taxRate': 0, 'taxAmount': 0},
        ],
      };

  Future<List<QuotationData>> byNumber(String no) =>
      (db.select(db.quotations)..where((q) => q.quotationNumber.equals(no))).get();

  test('016 POST بـstatus=approved من مستخدم بلا quotes_manage ⇒ 409 invalid_initial_status ولا صف', () async {
    final (s, j) = await send('POST', '/api/quotations', author, createBody('BD-1', status: 'approved'));
    expect(s, 409, reason: '$j');
    expect(j['code'], 'invalid_initial_status');
    expect(await byNumber('BD-1'), isEmpty);
  });

  test('017 POST بـstatus=converted مع convertedToInvoiceId ⇒ 409 ولا صف', () async {
    final inv = await realInvoice();
    final (s, j) = await send('POST', '/api/quotations', author,
        createBody('BD-2', status: 'converted', link: inv));
    expect(s, 409, reason: '$j');
    expect(await byNumber('BD-2'), isEmpty);
  });

  test('018 عميل 200 بحمولته الحقيقية (status=draft أو بلا status) ⇒ 200 والحالة draft', () async {
    final (s1, j1) = await send('POST', '/api/quotations', author, createBody('BD-3', status: 'draft'));
    expect(s1, 200, reason: '$j1');
    final (s2, j2) = await send('POST', '/api/quotations', author, createBody('BD-4'));
    expect(s2, 200, reason: '$j2');
    expect((await byNumber('BD-3')).single.status, 'draft');
    expect((await byNumber('BD-4')).single.status, 'draft');
  });

  test('019 PUT /api/quotations/<id> بـstatus=approved لا يغيّر الحالة (تُتجاهل) ويحدّث غيرها', () async {
    final q = await quotation();
    final (s, j) = await send('PUT', '/api/quotations/$q', author, {'notes': 'ملاحظة', 'status': 'approved'});
    expect(s, 200, reason: '$j');
    final r = await row(q);
    expect(r.status, 'draft');
    expect(r.notes, 'ملاحظة');
  });

  test('020 PUT بـstatus=converted/cancelled من الجسم لا أثر له؛ ومعتمد يبقى معتمداً عند إرسال draft', () async {
    final q = await quotation(status: 'approved');
    for (final st in ['converted', 'cancelled', 'draft']) {
      final (s, j) = await send('PUT', '/api/quotations/$q', author, {'notes': 'x', 'status': st});
      expect(s, 200, reason: '$j');
      expect((await row(q)).status, 'approved', reason: st);
    }
  });
}