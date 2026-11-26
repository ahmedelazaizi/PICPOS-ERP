// P3-ب1 (schema 201 §3-ج، المفصل 2، بند 7): فحص الصلاحية على الخادم بفرع
// الطلب المشتق عبر مسار HTTP حقيقي (shelf_io على loopback)، ومنع التصعيد
// الذاتي على مسارات إدارة المستخدمين/الأدوار.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_data_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

void main() {
  late AppDatabase db;
  late int b1;
  late int b2;
  late HttpServer server;
  late HttpClient client;

  Future<int> roleByName(String name) async =>
      (await db.getAllRoles()).firstWhere((r) => r.name == name).id;

  Future<int> mkUser(String name, int roleId) => db.into(db.users).insert(
      UsersCompanion.insert(
          username: 'usr_$name',
          passwordHash: 'x',
          displayName: name,
          roleId: Value(roleId)));

  Future<void> grant(int user, int branch, String code, String effect) =>
      db.into(db.userBranchPermissions).insert(
          UserBranchPermissionsCompanion.insert(
              userId: user,
              permissionCode: code,
              branchId: Value(branch),
              effect: Value(effect)));

  setUp(() async {
    db = AppDatabase.forTesting();
    b1 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ١'));
    b2 = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'فرع ٢'));
    // مسار حقيقي: الوسيط يحقن هوية الجلسة وفرع الجهاز المقترن كما يفعل
    // ApiAuthMiddleware، والمسار نفسه يستدعي requirePermission.
    Handler inner = (request) async {
      final code = request.requestedUri.queryParameters['code']!;
      final denied = await ApiUserCtx.requirePermission(request, db, code);
      return denied ?? Response.ok('ok');
    };
    final handler = (Request request) {
      final uid = int.parse(request.headers['x-test-user']!);
      final dev = request.headers['x-test-device-branch'];
      return inner(request.change(context: {
        ApiUserCtx.userIdKey: uid,
        if (dev != null) 'lanDeviceBranchId': int.parse(dev),
      }));
    };
    server = await shelf_io.serve(handler, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await db.close();
  });

  Future<int> hit(int user, String code,
      {int? deviceBranch, int? branchParam}) async {
    final q = {
      'code': code,
      if (branchParam != null) 'branch_id': '$branchParam',
    };
    final uri = Uri.http('127.0.0.1:${server.port}', '/x', q);
    final req = await client.getUrl(uri);
    req.headers.set('x-test-user', '$user');
    if (deviceBranch != null) {
      req.headers.set('x-test-device-branch', '$deviceBranch');
    }
    final res = await req.close();
    await res.drain<void>();
    return res.statusCode;
  }

  test('001 (ب) HTTP: deny في B1 ⇒ الجهاز المقترن بـB1 يُرفض وB2 يُقبل', () async {
    final u = await mkUser('c1', await roleByName('كاشير'));
    await db.setUserBranchAccess(u, [b1, b2]);
    await grant(u, b1, 'pos_access', 'deny');
    expect(await hit(u, 'pos_access', deviceBranch: b1), 403);
    expect(await hit(u, 'pos_access', deviceBranch: b2), 200);
    expect(await hit(u, 'pos_access'), 200, reason: 'بلا فرع قابل للاشتقاق');
  });

  test('002 (ج) HTTP: allow في B1 ⇒ يُقبل في B1 ويُرفض في B2', () async {
    final u = await mkUser('c2', await roleByName('كاشير'));
    await db.setUserBranchAccess(u, [b1, b2]);
    await grant(u, b1, 'sales_delete', 'allow');
    expect(await hit(u, 'sales_delete', deviceBranch: b1), 200);
    expect(await hit(u, 'sales_delete', deviceBranch: b2), 403);
    expect(await hit(u, 'sales_delete'), 403);
  });

  test('003 HTTP: branch_id المقصوص لسطح المكتب يسري كاقتران الهاتف', () async {
    final u = await mkUser('c3', await roleByName('كاشير'));
    await db.setUserBranchAccess(u, [b1, b2]);
    await grant(u, b1, 'pos_access', 'deny');
    expect(await hit(u, 'pos_access', branchParam: b1), 403);
    expect(await hit(u, 'pos_access', branchParam: b2), 200);
  });

  test('004 (د) HTTP: فرع لا يملكه المستخدم يُرفض (جهاز أو branch_id)', () async {
    final u = await mkUser('c4', await roleByName('كاشير'));
    await db.setUserBranchAccess(u, [b1]);
    await grant(u, b1, 'sales_delete', 'allow');
    expect(await hit(u, 'sales_delete', deviceBranch: b2), 403);
    expect(await hit(u, 'sales_delete', branchParam: b2), 403);
    expect(await hit(u, 'pos_access', branchParam: b2), 403,
        reason: 'حتى لكود تمنحه المجموعة: الفرع غريب');
    expect(await hit(u, 'sales_delete', branchParam: b1), 200);
  });

  test('005 مستخدم بلا صفوف: لا اشتقاق ولا رفض لفرع غريب (السلوك السابق)',
      () async {
    final u = await mkUser('c5', await roleByName('كاشير'));
    await db.setUserBranchAccess(u, [b1]);
    expect(await hit(u, 'pos_access', branchParam: b2), 200);
    expect(await hit(u, 'pos_access', deviceBranch: b2), 200);
    expect(await hit(u, 'sales_delete', branchParam: b1), 403);
  });

  test('006 فرع المستند يُفحص عليه الكود (documentBranchId)', () async {
    final u = await mkUser('c6', await roleByName('كاشير'));
    await db.setUserBranchAccess(u, [b1, b2]);
    await grant(u, b1, 'pos_access', 'deny');
    Request req() => Request('POST', Uri.parse('http://x/api/x'),
        context: {ApiUserCtx.userIdKey: u});
    expect(
        (await ApiUserCtx.requirePermission(req(), db, 'pos_access',
                documentBranchId: b1))!
            .statusCode,
        403);
    expect(
        await ApiUserCtx.requirePermission(req(), db, 'pos_access',
            documentBranchId: b2),
        isNull);
  });

  test('007 مدير النظام (مدير مجموعة) غير مقيّد بفرع، وdeny يطبَّق عليه', () async {
    await db.setUserBranchAccess(1, [b1]); // حتى مع صف وصول، المدير عام
    expect(await hit(1, 'pos_access', branchParam: b2), 200);
    await grant(1, b1, 'pos_access', 'deny');
    expect(await hit(1, 'pos_access', deviceBranch: b1), 403);
    expect(await hit(1, 'pos_access', deviceBranch: b2), 200);
  });

  // ── بند 7: منع التصعيد الذاتي ─────────────────────────────────────────

  group('منع التصعيد الذاتي (مسارات users/roles)', () {
    late ApiDataHandler handler;
    late int mgrRole;
    late int narrowRole;
    late int wideRole;
    late int mgr;
    late int target;

    Future<int> role(String name, List<String> codes) async {
      final id = await db.insertRole(name: name);
      final all = await db.getAllPermissions();
      final ids = [
        for (final c in codes) all.firstWhere((p) => p.code == c).id,
      ];
      await db.setRolePermissions(id, ids);
      return id;
    }

    Request put(int actor, int id, Map<String, dynamic> body) => Request(
        'PUT', Uri.parse('http://x/api/users/$id'),
        body: jsonEncode(body),
        context: {ApiUserCtx.userIdKey: actor});

    Request setPerms(int actor, int roleId, List<String> codes) => Request(
        'POST', Uri.parse('http://x/api/roles/$roleId/permissions'),
        body: jsonEncode({'permissionCodes': codes}),
        context: {ApiUserCtx.userIdKey: actor});

    setUp(() async {
      handler = ApiDataHandler(db, {});
      mgrRole = await role('مدير_تجريبي', [
        PermissionCodes.usersManage,
        PermissionCodes.rolesManage,
        'pos_access',
      ]);
      narrowRole = await role('ضيق', ['pos_access']);
      wideRole = await role('واسع', ['pos_access', 'sales_delete']);
      mgr = await mkUser('mgr', mgrRole);
      target = await mkUser('tgt', await roleByName('كاشير'));
    });

    Future<int?> roleOf(int u) async =>
        (await db.getUserByIdRaw(u))!.roleId;

    test('001 (هـ) المستخدم لا يغيّر مجموعته هو', () async {
      final r = await handler.putUser(put(mgr, mgr, {'roleId': narrowRole}), '$mgr');
      expect(r.statusCode, 403);
      expect(await roleOf(mgr), mgrRole);
    });

    test('002 (هـ) لا يمنح غيره دوراً فيه ما لا يملكه', () async {
      final before = await roleOf(target);
      final r =
          await handler.putUser(put(mgr, target, {'roleId': wideRole}), '$target');
      expect(r.statusCode, 403);
      expect(await roleOf(target), before);
    });

    test('003 يمنح غيره دوراً أكواده كلها عنده', () async {
      final r = await handler
          .putUser(put(mgr, target, {'roleId': narrowRole}), '$target');
      expect(r.statusCode, 200);
      expect(await roleOf(target), narrowRole);
    });

    test('003ب إنشاء مستخدم بدور واسع مرفوض لغير المدير ومسموح للمدير', () async {
      Request post(int actor, int roleId, String name) => Request(
          'POST', Uri.parse('http://x/api/users'),
          body: jsonEncode({
            'username': name,
            'password': 'Passw0rd!x',
            'displayName': name,
            'roleId': roleId,
          }),
          context: {ApiUserCtx.userIdKey: actor});
      expect((await handler.postUser(post(mgr, wideRole, 'new_wide'))).statusCode,
          403);
      expect(
          (await db.select(db.users).get()).any((u) => u.username == 'new_wide'),
          isFalse);
      expect(
          (await handler.postUser(post(mgr, narrowRole, 'new_narrow'))).statusCode,
          isNot(403));
      expect((await handler.postUser(post(1, wideRole, 'new_wide2'))).statusCode,
          isNot(403));
    });

    test('004 مدير النظام مستثنى: يمنح دوراً واسعاً ويغيّر ما شاء', () async {
      final r =
          await handler.putUser(put(1, target, {'roleId': wideRole}), '$target');
      expect(r.statusCode, 200);
      expect(await roleOf(target), wideRole);
    });

    test('005 (هـ) تعديل صلاحيات الدور الذي هو فيه مرفوض', () async {
      final r = await handler.setRolePermissions(
          setPerms(mgr, mgrRole, ['pos_access', 'sales_delete']), '$mgrRole');
      expect(r.statusCode, 403);
      final codes =
          (await db.getPermissionsForRole(mgrRole)).map((p) => p.code).toSet();
      expect(codes, isNot(contains('sales_delete')));
    });

    test('006 لا يضيف لدور غيره كوداً لا يملكه، ويضيف ما يملكه', () async {
      var r = await handler.setRolePermissions(
          setPerms(mgr, narrowRole, ['pos_access', 'sales_delete']), '$narrowRole');
      expect(r.statusCode, 403);
      r = await handler.setRolePermissions(
          setPerms(mgr, narrowRole, ['pos_access', PermissionCodes.usersManage]),
          '$narrowRole');
      expect(r.statusCode, 200);
      expect(
          (await db.getPermissionsForRole(narrowRole)).map((p) => p.code),
          contains(PermissionCodes.usersManage));
    });

    test('007 مدير النظام يضيف أي كود لأي دور', () async {
      final r = await handler.setRolePermissions(
          setPerms(1, narrowRole, ['pos_access', 'sales_delete']), '$narrowRole');
      expect(r.statusCode, 200);
    });

    test('008 مجموعة فرع المستخدم تُحسب مجموعته هو أيضاً', () async {
      final b = await db.into(db.branches).insert(BranchesCompanion.insert(name: 'ف'));
      await db.setUserBranchAccess(mgr, [b]);
      await (db.update(db.userBranchAccess)..where((a) => a.userId.equals(mgr)))
          .write(UserBranchAccessCompanion(roleId: Value(wideRole)));
      final r = await handler.setRolePermissions(
          setPerms(mgr, wideRole, ['pos_access']), '$wideRole');
      expect(r.statusCode, 403);
    });
  });
}
