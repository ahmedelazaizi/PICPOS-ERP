// ص-0 (موجة الصلاحيات الكاملة): المنحُ «المشروط بموافقة» (`grant_mode =
// conditional`) يُفرَض على الخادم. كان `ApiUserCtx.requirePermission` يعدّ وجودَ
// صفِّ `role_permissions` منحاً كاملاً بصرف النظر عن `grant_mode`، فيتجاوز دورٌ
// مشروطٌ بموافقة المدير الموافقةَ بالاستدعاء المباشر للـAPI.
//
// المسارُ الحقيقيّ: `POST /api/delivery-notes/<id>/confirm` على ApiHandler فوق
// shelf_io (صلاحيةُ `delivery_notes_confirm` بفرع المستند). العقد:
//   * مشروط + بلا X-Approval-Proof ⇒ 403؛ ومع إثباتٍ لهذا الكود ⇒ 200.
//   * allow العادي يمرّ بلا إثبات؛ غير الممنوح يُرفض.
//   * إثباتُ كودٍ مختلف ⇒ مرفوض.
//   * القراءةُ (GET) بوّابةُ دخولٍ لا إجراء: المشروطُ يمرّ كما كان.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_session_token.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/api/approval_proof.dart';
import 'package:picpos_erp/services/stock_shortage_policy_service.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import '../scenarios/scenario_world.dart';

const _confirm = 'delivery_notes_confirm';
const _cancel = 'delivery_notes_cancel';
const _view = 'delivery_notes_view';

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

  Future<int> permId(String code) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == code).id;

  /// دورٌ مخصَّص: [allow] ممنوحةٌ كاملاً، [conditional] ممنوحةٌ بموافقة.
  Future<int> mkRole(String name,
      {List<String> allow = const [], List<String> conditional = const []}) async {
    final id = await db.insertRole(name: name);
    final ids = <int>[];
    final modes = <int, String>{};
    for (final c in allow) {
      final p = await permId(c);
      ids.add(p);
      modes[p] = PermissionCodes.grantAllow;
    }
    for (final c in conditional) {
      final p = await permId(c);
      ids.add(p);
      modes[p] = PermissionCodes.grantConditional;
    }
    await db.setRolePermissions(id, ids, modes: modes);
    return id;
  }

  Future<int> mkUser(String name, int roleId) async {
    final u = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'usr_$name',
        passwordHash: 'x',
        displayName: name,
        roleId: Value(roleId)));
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

  setUp(() async {
    StockShortagePolicyService.resetCacheForTest();
    ApiSessionToken.setKeyForTesting('conditional-grant-key');
    ApprovalProofStore.resetForTesting();
    w = await ScenarioWorld.create();
    db = w.db;
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    prod = await w.addProduct('Q', price: 100, cost: 60, stock: 500);
    cust = await w.addCustomer('عميل');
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
    StockShortagePolicyService.resetCacheForTest();
    await w.dispose();
  });

  Future<(int, Map<String, dynamic>)> call(
    String method,
    String path,
    int user, {
    Object? body,
    Map<String, String> headers = const {},
  }) async {
    final req = await client.openUrl(
        method, Uri.http('127.0.0.1:${server.port}', path));
    req.headers.set('x-test-user', '$user');
    headers.forEach(req.headers.set);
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

  /// إذنُ تسليمٍ جديدٌ غيرُ مؤكَّد في فرع [branch] (يُصدره المدير)؛ يرجع معرّفَه.
  Future<int> newNote(int branch) async {
    final r = await w.sell([w.line(prod, 10, 100)], customerId: cust, method: 'cash');
    final inv = r.invoiceId!;
    await db.customStatement('UPDATE sales_invoices SET branch_id=$branch WHERE id=$inv');
    final item = (await db.getSalesInvoiceItems(inv)).first.id;
    final (s, n) = await call('POST', '/api/delivery-notes', admin, body: {
      'invoiceId': inv,
      'lines': [
        {'invoiceItemId': item, 'qty': 2},
      ],
    });
    expect(s, 201, reason: 'تهيئةُ الإذن بالمدير: $n');
    return n['id'] as int;
  }

  Future<String> statusOf(int id) async =>
      (await (db.select(db.deliveryNotes)..where((x) => x.id.equals(id))).getSingle())
          .status;

  String proofFor(String code, int requester) => ApprovalProof.mint(
      permission: code, requesterId: requester, approverId: admin)!;

  Map<String, String> withProof(String code, int requester, String idem) => {
        'x-approval-proof': proofFor(code, requester),
        'x-idempotency-key': idem,
      };

  group('الدور المشروط على مسار كتابة حقيقي', () {
    test('001 مشروط بلا إثبات ⇒ 403 والإذنُ لا يتغيّر', () async {
      final role = await mkRole('مشروط_تأكيد', conditional: [_confirm]);
      final u = await mkUser('cond1', role);
      final id = await newNote(b1);
      final (s, _) = await call('POST', '/api/delivery-notes/$id/confirm', u, body: {});
      expect(s, 403, reason: 'المنحُ المشروط لا يُنفَّذ بلا موافقة');
      expect(await statusOf(id), 'not_delivered');
    });

    test('002 مشروط + إثبات صالح لهذا الكود والمستخدم ⇒ 200', () async {
      final role = await mkRole('مشروط_تأكيد2', conditional: [_confirm]);
      final u = await mkUser('cond2', role);
      final id = await newNote(b1);
      final (s, j) = await call('POST', '/api/delivery-notes/$id/confirm', u,
          body: {}, headers: withProof(_confirm, u, 'k-002'));
      expect(s, 200, reason: '$j');
      expect(await statusOf(id), isNot('not_delivered'));
    });

    test('003 allow العادي يمرّ بلا إثبات', () async {
      final role = await mkRole('كامل_تأكيد', allow: [_confirm]);
      final u = await mkUser('allow3', role);
      final id = await newNote(b1);
      final (s, j) = await call('POST', '/api/delivery-notes/$id/confirm', u, body: {});
      expect(s, 200, reason: '$j');
    });

    test('004 غير الممنوح يُرفض', () async {
      final role = await mkRole('بلا_تأكيد', allow: [_view]);
      final u = await mkUser('none4', role);
      final id = await newNote(b1);
      final (s, _) = await call('POST', '/api/delivery-notes/$id/confirm', u, body: {});
      expect(s, 403);
      expect(await statusOf(id), 'not_delivered');
    });

    test('005 إثباتٌ لكودٍ مختلف على منحٍ مشروط ⇒ مرفوض', () async {
      final role = await mkRole('مشروط_تأكيد5', conditional: [_confirm, _cancel]);
      final u = await mkUser('cond5', role);
      final id = await newNote(b1);
      final (s, j) = await call('POST', '/api/delivery-notes/$id/confirm', u,
          body: {}, headers: withProof(_cancel, u, 'k-005'));
      expect(s, 403, reason: '$j');
      expect(await statusOf(id), 'not_delivered');
    });

    test('006 إثباتٌ لمستخدمٍ آخر ⇒ مرفوض', () async {
      final role = await mkRole('مشروط_تأكيد6', conditional: [_confirm]);
      final u = await mkUser('cond6', role);
      final other = await mkUser('other6', role);
      final id = await newNote(b1);
      final (s, _) = await call('POST', '/api/delivery-notes/$id/confirm', u,
          body: {}, headers: withProof(_confirm, other, 'k-006'));
      expect(s, 403);
      expect(await statusOf(id), 'not_delivered');
    });

    test('007 القراءة (GET) بوّابةُ دخول: المشروطُ يمرّ بلا إثبات', () async {
      final role = await mkRole('مشروط_عرض', conditional: [_view]);
      final u = await mkUser('cond7', role);
      await newNote(b1);
      expect((await call('GET', '/api/delivery-notes', u)).$1, 200);
    });

    test('008 مدير النظام يمرّ بلا إثبات كما كان', () async {
      final id = await newNote(b1);
      expect((await call('POST', '/api/delivery-notes/$id/confirm', admin, body: {})).$1, 200);
    });
  });

  group('بفرع المستند (documentBranchId) والمنح الفردي', () {
    test('101 صفوفُ منحٍ فرديةٌ لكودٍ آخر + دورٌ مشروط ⇒ مشروطٌ في فرع المستند',
        () async {
      final role = await mkRole('مشروط_تأكيد101', conditional: [_confirm]);
      final u = await mkUser('cond101', role);
      await grant(u, _view, 'allow', b1); // يفعّل مسارَ المحلِّل لكل فرع
      final id = await newNote(b1);
      expect((await call('POST', '/api/delivery-notes/$id/confirm', u, body: {})).$1, 403);
      final (s, j) = await call('POST', '/api/delivery-notes/$id/confirm', u,
          body: {}, headers: withProof(_confirm, u, 'k-101'));
      expect(s, 200, reason: '$j');
    });

    test('102 منحٌ فرديٌّ صريحٌ allow لنفس الكود يرفع الشرطَ (لا يُكسَر)', () async {
      final role = await mkRole('مشروط_تأكيد102', conditional: [_confirm]);
      final u = await mkUser('cond102', role);
      await grant(u, _confirm, 'allow', b1);
      final id = await newNote(b1);
      final (s, j) = await call('POST', '/api/delivery-notes/$id/confirm', u, body: {});
      expect(s, 200, reason: '$j');
    });

    test('103 منعٌ فرديٌّ يغلب دورَ allow ولا يفتحه إثبات', () async {
      final role = await mkRole('كامل_تأكيد103', allow: [_confirm]);
      final u = await mkUser('deny103', role);
      await grant(u, _confirm, 'deny', b1);
      final id = await newNote(b1);
      expect((await call('POST', '/api/delivery-notes/$id/confirm', u, body: {})).$1, 403);
    });

    test('104 مجموعةُ فرعٍ مشروطة: مشروطٌ في ذلك الفرع وكاملٌ في غيره', () async {
      final full = await mkRole('كامل_تأكيد104', allow: [_confirm]);
      final cond = await mkRole('مشروط_تأكيد104', conditional: [_confirm]);
      final u = await mkUser('branchrole104', full);
      await (db.update(db.userBranchAccess)
            ..where((a) => a.userId.equals(u) & a.branchId.equals(b1)))
          .write(UserBranchAccessCompanion(roleId: Value(cond)));
      final n1 = await newNote(b1);
      final n2 = await newNote(b2);
      expect((await call('POST', '/api/delivery-notes/$n1/confirm', u, body: {})).$1, 403,
          reason: 'فرع المستند b1 مجموعتُه مشروطة');
      final (s, j) = await call('POST', '/api/delivery-notes/$n2/confirm', u, body: {});
      expect(s, 200, reason: 'فرع b2 يرث المجموعة العامة allow: $j');
    });
  });

  group('مدير النظام والعمليات المالية الحرجة (بوّابة مباشرة)', () {
    Request post(int uid) => Request('POST', Uri.parse('http://localhost/api/x'),
        context: {ApiUserCtx.userIdKey: uid});

    Future<void> setAdminRow(String code, String? mode) async {
      final pid = await permId(code);
      await (db.delete(db.rolePermissions)
            ..where((r) => r.roleId.equals(1) & r.permissionId.equals(pid)))
          .go();
      if (mode != null) {
        await db.into(db.rolePermissions).insert(RolePermissionsCompanion.insert(
            roleId: 1, permissionId: pid, grantMode: Value(mode)));
      }
    }

    test('201 مديرُ النظام يمرّ على غير الحرج حتى لو صفُّه مشروط (كما كان)', () async {
      await setAdminRow(_confirm, PermissionCodes.grantConditional);
      expect(await ApiUserCtx.requirePermission(post(admin), db, _confirm), isNull);
    });

    test('202 الحرجةُ تبقى صريحةً لمدير النظام: بلا صفٍّ ⇒ 403', () async {
      final code = PermissionCodes.criticalFinancialOps.first;
      await setAdminRow(code, null);
      final r = await ApiUserCtx.requirePermission(post(admin), db, code);
      expect(r?.statusCode, 403);
    });

    test('203 الحرجةُ بصفٍّ allow ⇒ تمرّ؛ وبصفٍّ مشروط ⇒ 403 بلا إثبات', () async {
      final code = PermissionCodes.criticalFinancialOps.first;
      await setAdminRow(code, PermissionCodes.grantAllow);
      expect(await ApiUserCtx.requirePermission(post(admin), db, code), isNull);
      await setAdminRow(code, PermissionCodes.grantConditional);
      final r = await ApiUserCtx.requirePermission(post(admin), db, code);
      expect(r?.statusCode, 403);
    });
  });
}
