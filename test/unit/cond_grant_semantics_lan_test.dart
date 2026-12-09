// اختبار توصيف: يثبّت السلوك الحالي لمعنى المنح المشروط وليس ما يُراد؛ يتغير بقرار موثّق فقط.
//
// الطبقة (ب): مضيف LAN — `ApiUserCtx.requirePermission`
// (lib/services/api/api_user_context.dart:54-131، الفرع :102-108).
// القراءة (GET) = `userHasPermission`؛ الإجراء (POST/PUT/PATCH/DELETE) =
// `userGrantMode == allow`. الناتج: allowed (null) / denied (403 lacks
// permission) / needsApproval (403 + code=approval_required).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:shelf/shelf.dart';

const _fin = PermissionCodes.accountingJournalApprove; // approve_journal
const _non = PermissionCodes.posDiscount; // pos_discount

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  // ⚠️ لا `db.close()` — يعلّق في المنطقة الوهميّة (كما في الاختبارات القائمة).

  Future<int> permId(String code) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == code).id;

  Future<int> userWith(String code, String? mode) async {
    final roleId = await db.insertRole(name: 'lan_${mode ?? 'none'}_$code');
    final other = await permId(PermissionCodes.posAccess);
    final ids = [other];
    final modes = <int, String>{other: PermissionCodes.grantAllow};
    if (mode != null) {
      final id = await permId(code);
      ids.add(id);
      modes[id] = mode;
    }
    await db.setRolePermissions(roleId, ids, modes: modes);
    return db.createUser(
      username: 'lan_${mode ?? 'none'}_$code',
      password: 'pw-lan-${mode ?? 'none'}-$code-7Kd',
      displayName: 'u',
      roleId: roleId,
    );
  }

  /// يُرجع allowed | denied | needsApproval.
  Future<String> outcome(String method, int uid, String code) async {
    final r = await ApiUserCtx.requirePermission(
      Request(method, Uri.parse('http://localhost:8080/api/x'),
          context: {ApiUserCtx.userIdKey: uid}),
      db,
      code,
    );
    if (r == null) return 'allowed';
    expect(r.statusCode, 403);
    final body = jsonDecode(await r.readAsString()) as Map;
    return body['code'] == 'approval_required' ? 'needsApproval' : 'denied';
  }

  for (final code in [_fin, _non]) {
    group('مضيف LAN — $code', () {
      test('إجراء POST: كامل=allowed، مشروط=needsApproval، بلا منح=denied',
          () async {
        final full = await userWith(code, PermissionCodes.grantAllow);
        final cond = await userWith(code, PermissionCodes.grantConditional);
        final none = await userWith(code, null);
        expect(await outcome('POST', full, code), 'allowed');
        expect(await outcome('POST', cond, code), 'needsApproval');
        expect(await outcome('POST', none, code), 'denied');
      });

      test('قراءة GET: كامل=allowed، مشروط=allowed، بلا منح=denied', () async {
        final full = await userWith(code, PermissionCodes.grantAllow);
        final cond = await userWith(code, PermissionCodes.grantConditional);
        final none = await userWith(code, null);
        expect(await outcome('GET', full, code), 'allowed');
        expect(await outcome('GET', cond, code), 'allowed',
            reason: 'القراءة بوّابة دخول: المشروط يمرّ');
        expect(await outcome('GET', none, code), 'denied');
      });
    });
  }

  test('بلا جلسة موقَّعة: 401 (error) لا allowed ولا denied', () async {
    final r = await ApiUserCtx.requirePermission(
        Request('POST', Uri.parse('http://localhost:8080/api/x')), db, _fin);
    expect(r!.statusCode, 401);
  });
}
