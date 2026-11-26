// P3-ج1 (schema 201 §2-ج، الملحق أ-12): مسارات إذن التسليم على المضيف عبر HTTP
// حقيقي (shelf_io على loopback + ApiHandler.buildRouter()) فوق عالَم مبيعات
// حقيقي: الصلاحيات **بفرع الفاتورة** (منعٌ فرديٌّ في فرع الفاتورة يُرفض وفي فرع آخر
// يُقبل، حتى لو كان فرعُ الجهاز غيرَه)، الدورة الكاملة، الحدود، لا PUT، لا صفَّ
// في الصندوق الصادر، وتزامنُ طلبين على الترقيم.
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
  'delivery_notes_view',
  'delivery_notes_issue',
  'delivery_notes_confirm',
  'delivery_notes_cancel',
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
  const admin = 1;

  Future<int> mkUser(String name) async {
    final role = (await db.getAllRoles()).firstWhere((r) => r.name == 'كاشير').id;
    final u = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'usr_$name',
        passwordHash: 'x',
        displayName: name,
        roleId: Value(role)));
    await db.setUserBranchAccess(u, [b1, b2]);
    return u;
  }

  Future<void> grant(int user, String code, String effect, int branch) =>
      db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: user,
              permissionCode: code,
              branchId: Value(branch),
              effect: Value(effect)));

  /// مستخدم يملك الأكواد الأربعة في كل الفروع (0) إلا [denied] في فرع [deniedAt].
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
      final r = request.change(context: {
        ApiUserCtx.userIdKey: uid,
        if (dev != null) 'lanDeviceBranchId': int.parse(dev),
      });
      return router.call(r);
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    StockShortagePolicyService.resetCacheForTest();
    await w.dispose();
  });

  Future<(int, Map<String, dynamic>)> call(
    String method,
    String path,
    int user, {
    Object? body,
    Map<String, String>? query,
    int? deviceBranch,
  }) async {
    final uri = Uri.http('127.0.0.1:${server.port}', path, query);
    final req = await client.openUrl(method, uri);
    req.headers.set('x-test-user', '$user');
    if (deviceBranch != null) {
      req.headers.set('x-test-device-branch', '$deviceBranch');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(body is String ? body : json.encode(body)));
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

  /// فاتورة بكمية [qty] في الفرع [branch]؛ (معرّف، سطر).
  Future<(int, int)> invoiceIn(int branch, double qty, {String method = 'cash'}) async {
    final r = await w.sell([w.line(prod, qty, 100)], customerId: cust, method: method);
    final id = r.invoiceId!;
    await db.customStatement('UPDATE sales_invoices SET branch_id=$branch WHERE id=$id');
    return (id, (await db.getSalesInvoiceItems(id)).first.id);
  }

  Map<String, dynamic> issueBody(int inv, int item, double qty) => {
        'invoiceId': inv,
        'lines': [
          {'invoiceItemId': item, 'qty': qty},
        ],
      };

  test('001 بلا صلاحية ⇒ 403 على كل مسارات الإذن', () async {
    final c = await mkUser('c1');
    final (inv, item) = await invoiceIn(b1, 10);
    final (s, n) = await call('POST', '/api/delivery-notes', admin,
        body: issueBody(inv, item, 2));
    expect(s, 201);
    final id = n['id'];
    expect((await call('GET', '/api/delivery-notes', c)).$1, 403);
    expect((await call('GET', '/api/delivery-notes/$id', c)).$1, 403);
    expect((await call('GET', '/api/delivery-notes/invoice-search', c)).$1, 403);
    expect((await call('GET', '/api/delivery-notes/invoice/$inv', c)).$1, 403);
    expect((await call('POST', '/api/delivery-notes', c, body: issueBody(inv, item, 1))).$1, 403);
    expect((await call('POST', '/api/delivery-notes/$id/confirm', c, body: {})).$1, 403);
    expect((await call('POST', '/api/delivery-notes/$id/cancel', c, body: {'reason': 'x'})).$1, 403);
    final row = await (db.select(db.deliveryNotes)..where((x) => x.id.equals(id as int))).getSingle();
    expect(row.status, 'not_delivered');
    expect(row.cancelledAt, isNull);
  });

  for (final code in _codes) {
    test('002 $code بفرع الفاتورة: منعٌ فرديٌّ في فرعها يُرفض وفي فرعٍ آخر يُقبل', () async {
      final (inv1, item1) = await invoiceIn(b1, 10);
      final (inv2, item2) = await invoiceIn(b2, 10);
      final n1 = (await call('POST', '/api/delivery-notes', admin,
              body: issueBody(inv1, item1, 2)))
          .$2['id'];
      final n2 = (await call('POST', '/api/delivery-notes', admin,
              body: issueBody(inv2, item2, 2)))
          .$2['id'];
      final u = await mkOperator('op_$code', denied: code, deniedAt: b1);

      Future<(int, Map<String, dynamic>)> act(String forCode, bool inB1,
          {int? device}) {
        switch (forCode) {
          case 'delivery_notes_view':
            return call('GET', '/api/delivery-notes/${inB1 ? n1 : n2}', u,
                deviceBranch: device);
          case 'delivery_notes_issue':
            return call('POST', '/api/delivery-notes', u,
                body: inB1 ? issueBody(inv1, item1, 1) : issueBody(inv2, item2, 1),
                deviceBranch: device);
          case 'delivery_notes_confirm':
            return call('POST', '/api/delivery-notes/${inB1 ? n1 : n2}/confirm', u,
                body: {}, deviceBranch: device);
          default:
            return call('POST', '/api/delivery-notes/${inB1 ? n1 : n2}/cancel', u,
                body: {'reason': 'سبب'}, deviceBranch: device);
        }
      }

      // فرعُ الفاتورة (b1) مرفوض حتى لو كان فرعُ الجهاز b2: فرعُ المستند يغلب.
      expect((await act(code, true, device: b2)).$1, 403,
          reason: 'منعٌ في فرع الفاتورة');
      expect((await act(code, true)).$1, 403);
      // فرعٌ آخر مقبول حتى لو كان فرعُ الجهاز b1.
      final ok = await act(code, false, device: b1);
      expect(ok.$1, anyOf(200, 201), reason: 'مقبولٌ في فرعٍ آخر: ${ok.$2}');
      // وبقية الأكواد غير ممنوعة في b1.
      for (final other in _codes.where((c) => c != code)) {
        if (other == 'delivery_notes_confirm' || other == 'delivery_notes_cancel') {
          continue; // ستُغيّر حالةَ n1 فلا تُختبر هنا
        }
        final r = await act(other, true);
        expect(r.$1, anyOf(200, 201), reason: '$other غير ممنوع في b1');
      }
    });
  }

  test('003 الدورة الكاملة عبر HTTP: إصدار، قائمة، تأكيد، رفض مكرر، رفض إلغاء المسلَّم',
      () async {
    final (inv, item) = await invoiceIn(b1, 10);
    final (s, n) = await call('POST', '/api/delivery-notes', admin,
        body: {
          ...issueBody(inv, item, 4),
          'notes': 'ملاحظة',
          'deliveryAddress': 'عنوان',
          'clientRequestId': 'http-rid-0001',
        });
    expect(s, 201);
    expect(n['noteNumber'], 'DO-0000001');
    final id = n['id'] as int;

    final (_, list) = await call('GET', '/api/delivery-notes', admin);
    expect((list['notes'] as List).single['noteNumber'], 'DO-0000001');
    final (gs, one) = await call('GET', '/api/delivery-notes/$id', admin);
    expect(gs, 200);
    expect(one['status'], 'not_delivered');
    expect(one['notes'], 'ملاحظة');
    expect(one['deliveryAddress'], 'عنوان');
    expect((one['invoice'] as Map)['deliveryProgress'], 0);
    final (_, found) = await call('GET', '/api/delivery-notes/invoice-search', admin,
        query: {'q': ''});
    expect((found['invoices'] as List).map((r) => r['id']), contains(inv));
    final (is_, invJson) = await call('GET', '/api/delivery-notes/invoice/$inv', admin);
    expect(is_, 200);
    expect((invJson['lines'] as List).single['quantity'], 10);

    // إعادة المحاولة بالمفتاح نفسه لا تُنشئ إذناً ثانياً.
    final (rs, again) = await call('POST', '/api/delivery-notes', admin,
        body: {
          ...issueBody(inv, item, 4),
          'clientRequestId': 'http-rid-0001',
        });
    expect(rs, 201);
    expect(again['id'], id);

    expect((await call('POST', '/api/delivery-notes/$id/confirm', admin, body: {})).$1, 200);
    final (c2, e2) =
        await call('POST', '/api/delivery-notes/$id/confirm', admin, body: {});
    expect((c2, e2['code']), (409, 'already_confirmed'));
    final (c3, e3) = await call('POST', '/api/delivery-notes/$id/cancel', admin,
        body: {'reason': 'سبب'});
    expect((c3, e3['code']), (409, 'delivered_cannot_cancel'));
    final (_, after) = await call('GET', '/api/delivery-notes/$id', admin);
    expect(after['status'], 'delivered');
    expect((after['invoice'] as Map)['deliveryProgress'], 0.4);
  });

  test('004 الإلغاء بسبب إلزامي عبر HTTP ثم إعادة الإصدار', () async {
    final (inv, item) = await invoiceIn(b1, 10);
    final id = (await call('POST', '/api/delivery-notes', admin,
            body: issueBody(inv, item, 10)))
        .$2['id'];
    expect((await call('POST', '/api/delivery-notes/$id/cancel', admin, body: {})).$1, 400);
    expect((await call('POST', '/api/delivery-notes/$id/cancel', admin,
            body: {'reason': ' '}))
        .$1, 400);
    expect((await call('POST', '/api/delivery-notes', admin, body: issueBody(inv, item, 1))).$1,
        409);
    expect((await call('POST', '/api/delivery-notes/$id/cancel', admin,
            body: {'reason': 'كمية خاطئة'}))
        .$1, 200);
    final (gs, one) = await call('GET', '/api/delivery-notes/$id', admin);
    expect(gs, 200);
    expect(one['status'], 'not_delivered');
    expect(one['cancelled'], true);
    expect(one['cancelReason'], 'كمية خاطئة');
    expect((await call('POST', '/api/delivery-notes', admin, body: issueBody(inv, item, 10))).$1,
        201);
  });

  test('005 لا PUT ولا DELETE على الإذن (404/405)', () async {
    final (inv, item) = await invoiceIn(b1, 10);
    final id = (await call('POST', '/api/delivery-notes', admin,
            body: issueBody(inv, item, 2)))
        .$2['id'];
    for (final m in ['PUT', 'DELETE', 'PATCH']) {
      for (final p in ['/api/delivery-notes/$id', '/api/delivery-notes']) {
        final (s, _) = await call(m, p, admin, body: {'qty': 1});
        expect(s, anyOf(404, 405), reason: '$m $p');
      }
    }
    final row = await (db.select(db.deliveryNoteItems)).getSingle();
    expect(row.qty, 2, reason: 'لم يتغيّر شيء');
  });

  test('006 لا صف في الصندوق الصادر ولا أثر مخزني/مالي عبر HTTP', () async {
    final (inv, item) = await invoiceIn(b1, 10);
    Future<List<int>> counts() async => [
          (await db.select(db.syncOutbox).get()).length,
          for (final t in ['stock_movements', 'journal_entries', 'inventory_balances', 'safe_transactions'])
            (await db.customSelect('SELECT COUNT(*) AS v FROM $t').getSingle()).data['v'] as int,
        ];
    final before = await counts();
    final id = (await call('POST', '/api/delivery-notes', admin, body: issueBody(inv, item, 5)))
        .$2['id'];
    await call('POST', '/api/delivery-notes/$id/confirm', admin, body: {});
    final id2 = (await call('POST', '/api/delivery-notes', admin, body: issueBody(inv, item, 2)))
        .$2['id'];
    await call('POST', '/api/delivery-notes/$id2/cancel', admin, body: {'reason': 'س'});
    expect(await counts(), before);
  });

  test('007 ترقيم DO- تحت طلبين متزامنين: تسلسلٌ بلا ثقب ولا تكرار', () async {
    final a = await invoiceIn(b1, 10);
    final b = await invoiceIn(b1, 10);
    final r = await Future.wait([
      call('POST', '/api/delivery-notes', admin, body: issueBody(a.$1, a.$2, 3)),
      call('POST', '/api/delivery-notes', admin, body: issueBody(b.$1, b.$2, 3)),
    ]);
    expect(r.map((x) => x.$1), [201, 201]);
    final numbers = r.map((x) => x.$2['noteNumber'] as String).toList()..sort();
    expect(numbers, ['DO-0000001', 'DO-0000002']);
    final c = await invoiceIn(b1, 10);
    expect((await call('POST', '/api/delivery-notes', admin, body: issueBody(c.$1, c.$2, 3))).$2['noteNumber'],
        'DO-0000003');
  });

  test('008 الحدود عبر HTTP: qty ≤ 0، فاتورة غير موجودة، سطر ليس فيها، تجاوز، جسم تالف',
      () async {
    final (inv, item) = await invoiceIn(b1, 10);
    final (_, otherItem) = await invoiceIn(b1, 10);
    Future<(int, Map<String, dynamic>)> post(Object body) =>
        call('POST', '/api/delivery-notes', admin, body: body);
    expect((await post(issueBody(inv, item, 0))).$1, 400);
    expect((await post(issueBody(inv, item, -2))).$1, 400);
    expect((await post(issueBody(99999, item, 1))).$1, 404);
    expect((await post(issueBody(inv, otherItem, 1))).$1, 400);
    final (s, e) = await post(issueBody(inv, item, 11));
    expect((s, e['code']), (409, 'exceeds_remaining'));
    expect((await post('{not json')).$1, 400);
    expect((await post({'lines': []})).$1, 400);
    expect((await post({'invoiceId': inv})).$1, 400);
    expect((await post({'invoiceId': inv, 'lines': [{'invoiceItemId': 'x', 'qty': 1}]})).$1, 400);
    expect((await call('GET', '/api/delivery-notes/99999', admin)).$1, 404);
    expect((await call('GET', '/api/delivery-notes/abc', admin)).$1, 404);
    expect((await call('POST', '/api/delivery-notes/99999/confirm', admin, body: {})).$1, 404);
    expect((await call('GET', '/api/delivery-notes/invoice/99999', admin)).$1, 404);
    expect(await db.select(db.deliveryNotes).get(), isEmpty);
  });

  test('009 هويّة الجسم تخالف الجلسة ⇒ 403 ويُنسَب الإذن للجلسة', () async {
    final (inv, item) = await invoiceIn(b1, 10);
    final (s, _) = await call('POST', '/api/delivery-notes', admin,
        body: {...issueBody(inv, item, 1), 'userId': w.userId});
    expect(s, 403);
    final (s2, n) = await call('POST', '/api/delivery-notes', admin,
        body: {...issueBody(inv, item, 1), 'userId': admin});
    expect(s2, 201);
    final row = await (db.select(db.deliveryNotes)
          ..where((x) => x.id.equals(n['id'] as int)))
        .getSingle();
    expect(row.userId, admin);
  });

  test('010 فاتورة لها إذن لا تُلغى عبر HTTP (DELETE /api/sales) حتى تحت open', () async {
    final (inv, item) = await invoiceIn(b1, 10, method: 'credit');
    final id = (await call('POST', '/api/delivery-notes', admin, body: issueBody(inv, item, 2)))
        .$2['id'];
    final (s, e) = await call('DELETE', '/api/sales/$inv', admin);
    expect(s, 409);
    expect('${e['error']}', contains('ألغِ إذن التسليم أولاً'));
    await call('POST', '/api/delivery-notes/$id/cancel', admin, body: {'reason': 'س'});
    final (s2, _) = await call('DELETE', '/api/sales/$inv', admin);
    expect(s2, 200);
  });
}
