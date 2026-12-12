// بلاغ «منح فردي لا يتحدث» على المضيف عبر HTTP: مدير النظام يمنح `stock_view`
// لمستخدم دوره على مستوى الفرع «موظف مخزن»، بجهاز مقترن بالفرع الرئيسي.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

void main() {
  late AppDatabase db;
  late int main1;
  late int target;
  late HttpServer server;
  late HttpClient client;

  setUp(() async {
    db = AppDatabase.forTesting();
    main1 = await db
        .into(db.branches)
        .insert(BranchesCompanion.insert(name: 'الفرع الرئيسي'));
    final clerk = (await db.getAllRoles()).firstWhere((r) => r.name == 'موظف مخزن');
    target = await db.into(db.users).insert(UsersCompanion.insert(
        username: 'mahmoud',
        passwordHash: 'x',
        displayName: 'mahmoud',
        roleId: Value(clerk.id)));
    await db.setUserBranchAccess(target, [main1]);
    final router = ApiHandler(db).buildRouter();
    server = await shelf_io.serve((Request request) async {
      final r = request.change(context: {
        ApiUserCtx.userIdKey: 1,
        'lanDeviceBranchId': main1,
      });
      return router.call(r);
    }, InternetAddress.loopbackIPv4, 0);
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
    await db.close();
  });

  Future<(int, String)> put(String effect, {bool revoke = false}) async {
    final req = await client.openUrl(
        'PUT', Uri.http('127.0.0.1:${server.port}', '/api/user-branch-permissions'));
    req.headers.contentType = ContentType.json;
    req.add(utf8.encode(json.encode({
      'userId': target,
      'branchId': main1,
      'permissionCode': 'stock_view',
      'effect': effect,
      'reason': 'موظف مخزني جديد',
      if (revoke) 'revoke': true,
    })));
    final res = await req.close();
    return (res.statusCode, await res.transform(utf8.decoder).join());
  }

  test('المضيف: منح ثم منع ثم إرجاع stock_view يعيد 200 ويُسجَّل', () async {
    final a = await put('allow');
    expect(a.$1, 200, reason: a.$2);
    expect(
        await db.userHasPermission(target, 'stock_view', branchId: main1), isTrue);
    final d = await put('deny');
    expect(d.$1, 200, reason: d.$2);
    final r = await put('deny', revoke: true);
    expect(r.$1, 200, reason: r.$2);
    final logs = await db.select(db.fieldAuditLogs).get();
    expect(logs.map((l) => l.newValue), ['allow', 'deny', 'ملغى']);
  });
}
