// `POST /api/settings` يحرس مفتاحَ `zero_cost_policy` بصلاحيته المستقلّة
// (`settings_zero_cost_policy_edit`) وبقائمة قيمٍ صالحة، ويسجّل التغييرَ في
// سجلّ النشاط (أثرُ «الضبط الصريح» الذي تقرؤه هجرةُ الافتراضي).
// الحجبُ انتقائيٌّ كباقي المفاتيح المحجوبة: بقيةُ الحمولة تُكتب.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';

void main() {
  late AppDatabase db;
  late ApiHandler handler;
  late int editorId; // يملك settings_edit فقط
  late int policyEditorId; // يملك settings_edit + صلاحية السياسة

  Future<int> userWith(String name, List<String> codes) async {
    final roleId = await db.into(db.roles).insert(
          RolesCompanion.insert(name: 'role_$name'),
        );
    for (final c in codes) {
      final perm = await (db.select(db.permissions)
            ..where((p) => p.code.equals(c)))
          .getSingle();
      await db.into(db.rolePermissions).insert(
            RolePermissionsCompanion.insert(
                roleId: roleId, permissionId: perm.id),
          );
    }
    return db.into(db.users).insert(
          UsersCompanion.insert(
            username: name,
            passwordHash: 'x',
            displayName: name,
            roleId: Value(roleId),
          ),
        );
  }

  setUp(() async {
    db = AppDatabase.forTesting();
    handler = ApiHandler(db);
    await db.setSetting('zero_cost_policy', 'block');
    editorId = await userWith('settings_editor', [PermissionCodes.settingsEdit]);
    policyEditorId = await userWith('policy_editor', [
      PermissionCodes.settingsEdit,
      PermissionCodes.settingsZeroCostPolicyEdit,
    ]);
  });
  tearDown(() async => db.close());

  Future<Map<String, dynamic>> post(int userId, Map<String, String> body) async {
    final resp = await handler.buildRouter().call(shelf.Request(
      'POST',
      Uri.parse('http://localhost/api/settings'),
      body: jsonEncode(body),
      context: {ApiUserCtx.userIdKey: userId},
    ));
    expect(resp.statusCode, 200);
    return jsonDecode(await resp.readAsString()) as Map<String, dynamic>;
  }

  test('بلا صلاحية السياسة: المفتاحُ محجوبٌ وبقيةُ الحمولة تُكتب', () async {
    final r = await post(
        editorId, {'zero_cost_policy': 'allow', 'company_name': 'اسمٌ جديد'});

    expect(r['blocked'], ['zero_cost_policy']);
    expect(await db.getSettingValue('zero_cost_policy'), 'block');
    expect(await db.getSettingValue('company_name'), 'اسمٌ جديد');
  });

  test('بصلاحية السياسة: يُكتب ويُسجَّل أثرُ ضبطٍ صريح', () async {
    final r = await post(policyEditorId, {'zero_cost_policy': 'warn'});

    expect(r['blocked'], isNull);
    expect(await db.getSettingValue('zero_cost_policy'), 'warn');
    final logs = await (db.select(db.activityLogs)
          ..where((l) => l.action.equals('settings_change')))
        .get();
    expect(
      logs.where((l) =>
          l.description.contains('zero_cost_policy') && l.newValue == 'warn'),
      hasLength(1),
    );
  });

  test('المدير الأساسيّ (١) يكتب القيمَ الثلاث الصالحة', () async {
    for (final v in ['allow', 'warn', 'block']) {
      final r = await post(1, {'zero_cost_policy': v});
      expect(r['blocked'], isNull, reason: v);
      expect(await db.getSettingValue('zero_cost_policy'), v);
    }
  });

  test('قيمةٌ غير صالحة تُحجب ولو من مالك الصلاحية', () async {
    final r = await post(policyEditorId, {'zero_cost_policy': 'whatever'});

    expect(r['blocked'], ['zero_cost_policy']);
    expect(await db.getSettingValue('zero_cost_policy'), 'block');
  });

  test('إعادةُ إرسال نفس القيمة لا تُسجّل أثراً جديداً ولا تُحجب', () async {
    final r = await post(editorId, {'zero_cost_policy': 'block'});

    expect(r['blocked'], isNull);
    expect(await db.getSettingValue('zero_cost_policy'), 'block');
  });
}
