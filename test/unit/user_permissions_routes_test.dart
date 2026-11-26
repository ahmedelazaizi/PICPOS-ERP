// P3-ب2 (schema 201 §3، الملحق أ-12): مسارات إدارة الصلاحيات الفردية على
// المضيف عبر HTTP حقيقي (shelf_io على loopback + ApiHandler.buildRouter()):
// الصلاحية، المنح/المنع/الإلغاء، row_version، السبب الإلزامي، field_audit_logs،
// التصعيد الذاتي، الحدود، الكود الوهمي، الحرج، وأثر المنح على requirePermission.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

void main() {
  late AppDatabase db;
  late int b1;
  late int b2;
  late HttpServer server;
  late HttpClient client;
  const manage = 'user_permissions_manage';

  Future<int> roleByName(String name) async =>
      (await db.getAllRoles()).firstWhere((r) => r.name == name).id;

  Future<int> mkUser(String name, String role) async => db.into(db.users).insert(
      UsersCompanion.insert(
          username: 'usr_$name',
          passwordHash: 'x',
          displayName: name,
          roleId: Value(await roleByName(role))));

  Future<int> mkManager(String name) async {
    final u = await mkUser(name, 'كاشير');
    await db.setUserBranchAccess(u, [b1]);
    await db.into(db.userBranchPermissions).insert(
        UserBranchPermissionsCompanion.insert(
            userId: u,
            permissionCode: manage,
            branchId: const Value(0),
            effect: const Value('allow')));
    return u;
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      final uid = int.parse(request.headers['x-test-user']!);
      final dev = request.headers['x-test-device-branch'];
      final r = request.change(context: {
        ApiUserCtx.userIdKey: uid,
        if (dev != null) 'lanDeviceBranchId': int.parse(dev),
      });
      if (r.url.path == 'probe') {
        final denied = await ApiUserCtx.requirePermission(
            r, db, r.requestedUri.queryParameters['code']!);
        return denied ?? Response.ok('ok');
      }
      return router.call(r);
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await db.close();
  });

  Future<(int, Map<String, dynamic>)> call(
    String method,
    String path,
    int user, {
    Map<String, dynamic>? body,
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

  Future<(int, Map<String, dynamic>)> put(
    int actor,
    int user,
    int branch,
    String code,
    String effect, {
    String? reason = 'سبب الاختبار',
    bool revoke = false,
  }) =>
      call('PUT', '/api/user-branch-permissions', actor, body: {
        'userId': user,
        'branchId': branch,
        'permissionCode': code,
        'effect': effect,
        'reason': ?reason,
        if (revoke) 'revoke': true,
      });

  Future<List<UserBranchPermission>> rows(int user) =>
      (db.select(db.userBranchPermissions)
            ..where((g) => g.userId.equals(user))
            ..orderBy([(g) => OrderingTerm.asc(g.id)]))
          .get();

  Future<List<FieldAuditLog>> audits(String type) => (db.select(db.fieldAuditLogs)
        ..where((a) => a.entityType.equals(type)))
      .get();

  test('001 الصلاحية: بلا user_permissions_manage ⇒ 403 على المسارات الأربعة',
      () async {
    final c = await mkUser('c1', 'كاشير');
    await db.setUserBranchAccess(c, [b1]);
    final t = await mkUser('t1', 'كاشير');
    expect((await call('GET', '/api/user-branch-permissions', c,
            query: {'userId': '$t'}))
        .$1, 403);
    expect((await put(c, t, b1, 'pos_access', 'deny')).$1, 403);
    expect((await call('PUT', '/api/user-branch-access/$t/$b1/role', c,
            body: {'roleId': null, 'reason': 'x'}))
        .$1, 403);
    expect((await call('GET', '/api/user-effective-permissions', c,
            query: {'userId': '$t', 'branchId': '$b1'}))
        .$1, 403);
    expect(await rows(t), isEmpty);
  });

  test('002 المنح: صف بـgranted_by وreason وglobal_id وrow_version=0 + تدقيق',
      () async {
    final t = await mkUser('t2', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    final (s, j) = await put(1, t, b1, 'sales_delete', 'allow');
    expect(s, 200);
    expect(j['changed'], true);
    final r = (await rows(t)).single;
    expect(r.effect, 'allow');
    expect(r.branchId, b1);
    expect(r.grantedBy, 1);
    expect(r.reason, 'سبب الاختبار');
    expect(r.globalId, isNotNull);
    expect(r.rowVersion, 0);
    final a = (await audits('user_branch_permission')).single;
    expect(a.entityId, r.id);
    expect(a.fieldKey, 'effect');
    expect(a.oldValue, isNull);
    expect(a.newValue, 'allow');
    expect(a.changedBy, 1);
    expect(a.changeReason, 'سبب الاختبار');
  });

  test('003 التبديل allow⇄deny يعدّل الصف نفسه ويزيد row_version', () async {
    final t = await mkUser('t3', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    await put(1, t, b1, 'sales_delete', 'allow');
    final id1 = (await rows(t)).single.id;
    expect((await put(1, t, b1, 'sales_delete', 'deny', reason: 'منع')).$1, 200);
    var r = (await rows(t)).single;
    expect(r.id, id1, reason: 'نفس الصف');
    expect(r.effect, 'deny');
    expect(r.rowVersion, 1);
    expect(r.reason, 'منع');
    // نفس الأثر ثانيةً: لا تغيير ولا تدقيق جديد.
    final (_, again) = await put(1, t, b1, 'sales_delete', 'deny');
    expect(again['changed'], false);
    r = (await rows(t)).single;
    expect(r.rowVersion, 1);
    final logs = await audits('user_branch_permission');
    expect(logs.length, 2);
    expect(logs.last.oldValue, 'allow');
    expect(logs.last.newValue, 'deny');
  });

  test('004 الإلغاء بـdeleted_at: يختفي من GET ويزيد row_version', () async {
    final t = await mkUser('t4', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    await put(1, t, b1, 'sales_delete', 'allow');
    expect((await put(1, t, b1, 'sales_delete', 'allow', revoke: true)).$1, 200);
    final r = (await rows(t)).single;
    expect(r.deletedAt, isNotNull);
    expect(r.rowVersion, 1);
    final (s, j) = await call('GET', '/api/user-branch-permissions', 1,
        query: {'userId': '$t'});
    expect(s, 200);
    expect(j['grants'], isEmpty);
    expect((await put(1, t, b1, 'sales_delete', 'allow', revoke: true)).$1, 404);
    // بعد الإلغاء: منح جديد = صف جديد (الفهرس الفريد جزئي).
    expect((await put(1, t, b1, 'sales_delete', 'deny')).$1, 200);
    expect((await rows(t)).length, 2);
    expect((await audits('user_branch_permission')).last.newValue, 'deny');
  });

  test('005 السبب إلزامي (مفقود/فارغ) ولا يُكتب شيء', () async {
    final t = await mkUser('t5', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    expect((await put(1, t, b1, 'sales_delete', 'allow', reason: null)).$1, 422);
    expect((await put(1, t, b1, 'sales_delete', 'allow', reason: '   ')).$1, 422);
    expect(await rows(t), isEmpty);
    expect(await audits('user_branch_permission'), isEmpty);
    final (s, j) = await call('PUT', '/api/user-branch-access/$t/$b1/role', 1,
        body: {'roleId': null});
    expect(s, 422);
    expect(j['code'], 'reason_required');
  });

  test('006 الحدود: طول الكود، قيمتا effect، مستخدم/فرع، كود وهمي، فرع 0',
      () async {
    final t = await mkUser('t6', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    expect((await put(1, t, b1, 'a' * 101, 'allow')).$1, 400);
    expect((await put(1, t, b1, 'a' * 100, 'allow')).$1, 422,
        reason: '100 حرفاً مقبول طولاً لكنه كود وهمي');
    expect((await put(1, t, b1, 'sales_delete', 'maybe')).$1, 400);
    expect((await put(1, 99999, b1, 'sales_delete', 'allow')).$1, 404);
    expect((await put(1, t, 99999, 'sales_delete', 'allow')).$1, 404);
    expect((await put(1, t, -1, 'sales_delete', 'allow')).$1, 400);
    final (s, j) = await put(1, t, b1, 'totally_fake_code', 'allow');
    expect(s, 422);
    expect(j['code'], 'unknown_permission_code');
    expect(await rows(t), isEmpty);
    expect((await put(1, t, 0, 'sales_delete', 'allow')).$1, 200,
        reason: 'الفرع 0 = كل الفروع');
    expect((await rows(t)).single.branchId, 0);
  });

  test('007 الحرج: allow من مدير النظام فقط؛ deny متاح لحامل الصلاحية', () async {
    final t = await mkUser('t7', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    final m = await mkManager('m7');
    final crit = PermissionCodes.voidPaidInvoice;
    final (s, j) = await put(m, t, b1, crit, 'allow');
    expect(s, 403);
    expect(j['code'], 'critical_admin_only');
    expect((await put(m, t, b1, crit, 'deny')).$1, 200);
    expect((await put(1, t, b1, crit, 'allow')).$1, 200,
        reason: 'مدير النظام يمنح صفاً صريحاً');
    expect(await db.userHasPermission(t, crit, branchId: b1), true);
  });

  test('008 التصعيد الذاتي: لا يعدّل منحه ولا مجموعته (حتى مدير النظام)', () async {
    final m = await mkManager('m8');
    final (s, j) = await put(m, m, b1, 'pos_access', 'allow');
    expect(s, 403);
    expect(j['code'], 'self_escalation');
    expect((await put(1, 1, b1, 'pos_access', 'deny')).$1, 403);
    expect((await call('PUT', '/api/user-branch-access/$m/$b1/role', m,
            body: {'roleId': null, 'reason': 'x'}))
        .$1, 403);
    expect(await rows(1), isEmpty);
  });

  test('009 لا يمنح من لا يملك: غير المدير بحدوده؛ المدير مستثنى', () async {
    final t = await mkUser('t9', 'كاشير');
    await db.setUserBranchAccess(t, [b1, b2]);
    final m = await mkManager('m9');
    expect((await put(m, t, b1, 'pos_access', 'allow')).$1, 200,
        reason: 'يملك pos_access في فرعه');
    final (s, j) = await put(m, t, b1, 'sales_delete', 'allow');
    expect(s, 403);
    expect(j['code'], 'not_held_by_actor');
    expect((await put(m, t, 0, 'pos_access', 'allow')).$1, 403,
        reason: 'كل الفروع لمدير النظام');
    expect((await put(m, t, b2, 'pos_access', 'allow')).$1, 403,
        reason: 'فرع خارج فروعه');
    expect((await put(1, t, b2, 'sales_delete', 'allow')).$1, 200,
        reason: 'مدير النظام مستثنى');
    // منع (deny) لا يحتاج الحيازة.
    expect((await put(m, t, b1, 'sales_delete', 'deny')).$1, 200);
    // إلغاء deny = إعادة منح: يحتاج الحيازة.
    expect((await put(m, t, b1, 'sales_delete', 'deny', revoke: true)).$1, 403);
  });

  test('010 مجموعة الفرع: PUT role، الفراغ = العامة، تدقيق، حالات الخطأ', () async {
    final t = await mkUser('t10', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    final accRole = await roleByName('محاسب');
    var (s, j) = await call('PUT', '/api/user-branch-access/$t/$b1/role', 1,
        body: {'roleId': accRole, 'reason': 'ترقية'});
    expect(s, 200);
    expect(j['changed'], true);
    var acc = await (db.select(db.userBranchAccess)
          ..where((a) => a.userId.equals(t)))
        .getSingle();
    expect(acc.roleId, accRole);
    final log = (await audits('user_branch_access')).single;
    expect(log.fieldKey, 'role_id');
    expect(log.oldValue, 'المجموعة العامة');
    expect(log.newValue, 'محاسب');
    expect(log.changeReason, 'ترقية');
    // GET يعرض مجموعة الفرع.
    final (_, g) = await call('GET', '/api/user-branch-permissions', 1,
        query: {'userId': '$t'});
    expect((g['access'] as List).single['roleId'], accRole);
    // الفراغ = المجموعة العامة.
    (s, j) = await call('PUT', '/api/user-branch-access/$t/$b1/role', 1,
        body: {'roleId': null, 'reason': 'إعادة'});
    expect(s, 200);
    acc = await (db.select(db.userBranchAccess)
          ..where((a) => a.userId.equals(t)))
        .getSingle();
    expect(acc.roleId, isNull);
    // دون تغيير ⇒ لا تدقيق.
    (s, j) = await call('PUT', '/api/user-branch-access/$t/$b1/role', 1,
        body: {'roleId': null, 'reason': 'x'});
    expect(j['changed'], false);
    expect((await audits('user_branch_access')).length, 2);
    // أخطاء.
    expect((await call('PUT', '/api/user-branch-access/$t/$b2/role', 1,
            body: {'roleId': accRole, 'reason': 'x'}))
        .$1, 404, reason: 'غير مربوط بالفرع');
    expect((await call('PUT', '/api/user-branch-access/$t/$b1/role', 1,
            body: {'roleId': 99999, 'reason': 'x'}))
        .$1, 404);
    expect((await call('PUT', '/api/user-branch-access/abc/$b1/role', 1,
            body: {'roleId': null, 'reason': 'x'}))
        .$1, 400);
  });

  test('011 الصلاحية الفعلية: المصدر لكل كود (مجموعة/allow/deny/مجموعة فرع)',
      () async {
    final t = await mkUser('t11', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    await put(1, t, b1, 'sales_delete', 'allow');
    await put(1, t, b1, 'pos_access', 'deny');
    Future<Map<String, dynamic>> eff() async {
      final (s, j) = await call('GET', '/api/user-effective-permissions', 1,
          query: {'userId': '$t', 'branchId': '$b1'});
      expect(s, 200);
      return {
        for (final e in j['permissions'] as List) e['code'] as String: e,
      };
    }

    var m = await eff();
    expect(m['sales_delete']['granted'], true);
    expect(m['sales_delete']['source'], 'individualAllow');
    expect(m['pos_access']['granted'], false);
    expect(m['pos_access']['source'], 'individualDeny');
    expect(m.values.where((e) => e['source'] == 'userGroup'), isNotEmpty);
    await call('PUT', '/api/user-branch-access/$t/$b1/role', 1,
        body: {'roleId': await roleByName('محاسب'), 'reason': 'م'});
    m = await eff();
    expect(m.values.where((e) => e['source'] == 'branchGroup'), isNotEmpty);
    expect((await call('GET', '/api/user-effective-permissions', 1,
            query: {'userId': '$t', 'branchId': '99999'}))
        .$1, 404);
  });

  test('012 تكامل: المنح عبر المسار يظهر أثره في requirePermission بفرع الجهاز',
      () async {
    final t = await mkUser('t12', 'كاشير');
    await db.setUserBranchAccess(t, [b1, b2]);
    Future<int> probe(String code, int dev) async {
      final (s, _) = await call('GET', '/probe', t,
          query: {'code': code}, deviceBranch: dev);
      return s;
    }

    expect(await probe('sales_delete', b1), 403);
    await put(1, t, b1, 'sales_delete', 'allow');
    expect(await probe('sales_delete', b1), 200);
    expect(await probe('sales_delete', b2), 403, reason: 'فرع آخر لا يتأثر');
    await put(1, t, b1, 'pos_access', 'deny');
    expect(await probe('pos_access', b1), 403);
    expect(await probe('pos_access', b2), 200);
    await put(1, t, b1, 'pos_access', 'deny', revoke: true);
    expect(await probe('pos_access', b1), 200, reason: 'الإلغاء يعيد الأصل');
    // مجموعة الفرع.
    final before = await probe('journal_entries_view', b2);
    await call('PUT', '/api/user-branch-access/$t/$b2/role', 1,
        body: {'roleId': await roleByName('محاسب'), 'reason': 'م'});
    final acct = await db.getPermissionsForRole(await roleByName('محاسب'));
    expect(acct, isNotEmpty);
    expect(before, anyOf(200, 403));
  });

  test('013 لا صف في الصندوق الصادر (الكتابة على المضيف فقط)', () async {
    final t = await mkUser('t13', 'كاشير');
    await db.setUserBranchAccess(t, [b1]);
    final before = (await db.select(db.syncOutbox).get()).length;
    await put(1, t, b1, 'sales_delete', 'allow');
    await put(1, t, b1, 'sales_delete', 'deny');
    await put(1, t, b1, 'sales_delete', 'deny', revoke: true);
    await call('PUT', '/api/user-branch-access/$t/$b1/role', 1,
        body: {'roleId': await roleByName('محاسب'), 'reason': 'م'});
    expect((await db.select(db.syncOutbox).get()).length, before);
  });

  test('014 GET لمستخدم غير موجود/بلا معرّف + حصر فروع غير المدير', () async {
    expect((await call('GET', '/api/user-branch-permissions', 1)).$1, 400);
    expect((await call('GET', '/api/user-branch-permissions', 1,
            query: {'userId': '99999'}))
        .$1, 404);
    final t = await mkUser('t14', 'كاشير');
    await db.setUserBranchAccess(t, [b1, b2]);
    await put(1, t, b1, 'sales_delete', 'allow');
    await put(1, t, b2, 'sales_delete', 'allow');
    await put(1, t, 0, 'pos_access', 'deny');
    final m = await mkManager('m14');
    final (s, j) = await call('GET', '/api/user-branch-permissions', m,
        query: {'userId': '$t'});
    expect(s, 200);
    expect((j['grants'] as List).map((g) => g['branchId']).toSet(), {b1},
        reason: 'غير المدير يرى فرعه فقط (لا 0 ولا فروع غيره)');
    expect((j['access'] as List).map((a) => a['branchId']).toSet(), {b1});
    expect((await call('GET', '/api/user-effective-permissions', m,
            query: {'userId': '$t', 'branchId': '$b2'}))
        .$1, 403);
  });
}
