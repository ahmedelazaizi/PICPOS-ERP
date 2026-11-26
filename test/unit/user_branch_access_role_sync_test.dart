// DEFECT-121 (schema 201 §3-ج): مجموعةُ المستخدم في الفرع (`user_branch_access.role_id`)
// تصل قاعدةَ العميل باسم الدور وgid له، فيحسب العميلُ محلياً الصلاحيةَ الفعليةَ نفسها
// التي يحسبها المضيفُ لفرعه. وصفٌ لا يُحلّ محلياً يُتخطّى بلا انهيار (تعليق DEFECT-054)،
// والحقلان الجديدان لا يمسّان المفاتيحَ القديمة (توافق عميل 200).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/services/api/api_handler.dart';
import 'package:picpos_erp/services/api/api_user_context.dart';
import 'package:picpos_erp/services/sync/strategies/user_branch_access_sync_strategy.dart';
import 'package:shelf/shelf.dart';

import '../scenarios/scenario_world.dart';

const _code = 'purchases_create';

void main() {
  late ScenarioWorld host;
  late ScenarioWorld clientW;
  late AppDatabase hdb;
  late AppDatabase cdb;
  late int hostUser;
  late int clientUser;
  late int hostBranch;
  late int clientBranch;

  Future<int> mkBranch(AppDatabase db, String name) => db.into(db.branches).insert(
      BranchesCompanion.insert(name: name, globalId: const Value('gid-branch-x')));

  Future<int> mkUser(AppDatabase db) async {
    final role = (await db.getAllRoles()).firstWhere((r) => r.name == 'كاشير').id;
    return db.into(db.users).insert(UsersCompanion.insert(
        username: 'branch_user', passwordHash: 'x', displayName: 'u', roleId: Value(role)));
  }

  /// دور «مجموعة الفرع» يحمل الكود [_code]؛ [gid] لتمييزه بين الجهازين.
  Future<int> mkBranchRole(AppDatabase db, {String gid = 'gid-role-branch'}) async {
    final r = await db.into(db.roles).insert(RolesCompanion.insert(
        name: 'مجموعة الفرع', isSystemRole: const Value(false), globalId: Value(gid)));
    final p = await (db.select(db.permissions)..where((x) => x.code.equals(_code))).getSingle();
    await db.addPermissionToRole(r, p.id);
    return r;
  }

  Future<List<dynamic>> hostPayload() async {
    final router = ApiHandler(hdb).buildRouter();
    final res = await router.call(Request(
      'GET',
      Uri.parse('http://localhost/api/user-branch-access'),
      context: {ApiUserCtx.userIdKey: 1},
    ));
    expect(res.statusCode, 200);
    return (json.decode(await res.readAsString()) as Map<String, dynamic>)['user_branch_access']
        as List;
  }

  setUp(() async {
    host = await ScenarioWorld.create();
    clientW = await ScenarioWorld.create();
    hdb = host.db;
    cdb = clientW.db;
    hostBranch = await mkBranch(hdb, 'فرع');
    // معرّفا الفرع والدور يختلفان عمداً بين الجهازين.
    await cdb.into(cdb.branches).insert(BranchesCompanion.insert(name: 'فرع آخر'));
    clientBranch = await mkBranch(cdb, 'فرع');
    hostUser = await mkUser(hdb);
    clientUser = await mkUser(cdb);
    expect(clientUser, hostUser, reason: 'اللقطة تحمل userId الخام؛ نفس المعرّف في العالَمين');
  });

  tearDown(() async {
    await host.dispose();
    await clientW.dispose();
  });

  test('001 مضيف بمجموعة فرع تختلف عن العامة ⇒ العميل يحسب الصلاحية نفسها', () async {
    final hostRole = await mkBranchRole(hdb);
    await hdb.customStatement(
        'INSERT INTO user_branch_access (user_id, branch_id, role_id) '
        'VALUES ($hostUser, $hostBranch, $hostRole)');
    // العميل: دورٌ محلي بمعرّف مختلف (دور وهمي أولاً) ولا صفَّ وصولٍ بعد.
    await cdb.into(cdb.roles).insert(RolesCompanion.insert(
        name: 'دور وهمي', isSystemRole: const Value(false)));
    final clientRole = await mkBranchRole(cdb);
    expect(clientRole, isNot(hostRole));

    final hostAnswer = await hdb.userHasPermission(hostUser, _code, branchId: hostBranch);
    final globalAnswer = await hdb.userHasPermission(hostUser, _code);
    expect(hostAnswer, isTrue, reason: 'المجموعة تمنح الكود في هذا الفرع');
    expect(globalAnswer, isFalse, reason: 'الدور العام لا يمنحه');

    final payload = await hostPayload();
    expect(payload.single['roleName'], 'مجموعة الفرع');
    expect(payload.single['roleGlobalId'], 'gid-role-branch');
    // توافق عميل 200: المفاتيحُ القديمة بحالها.
    expect(payload.single['userId'], hostUser);
    expect(payload.single['branchId'], hostBranch);
    expect(payload.single['branchGlobalId'], 'gid-branch-x');

    // قبل المزامنة (لا صفَّ وصول) والعميل لا يعرف المجموعة ⇒ يرفض.
    expect(await cdb.userHasPermission(clientUser, _code, branchId: clientBranch), isFalse);

    await UserBranchAccessSyncStrategy(cdb).syncFromJson({'user_branch_access': payload});

    final row = await (cdb.select(cdb.userBranchAccess)
          ..where((a) => a.userId.equals(clientUser)))
        .getSingle();
    expect(row.branchId, clientBranch);
    expect(row.roleId, clientRole, reason: 'تحويلٌ إلى معرّف الدور المحلي لا الخام');
    expect(await cdb.userHasPermission(clientUser, _code, branchId: clientBranch),
        hostAnswer);
  });

  test('002 غاب الدور محلياً ⇒ يُتخطّى الوصف بلا انهيار ويبقى صفُّ الوصول', () async {
    final payload = [
      {
        'userId': clientUser,
        'branchId': hostBranch,
        'branchGlobalId': 'gid-branch-x',
        'roleName': 'دور غير موجود هنا',
        'roleGlobalId': 'gid-nope',
      }
    ];
    await UserBranchAccessSyncStrategy(cdb).syncFromJson({'user_branch_access': payload});
    final row = await (cdb.select(cdb.userBranchAccess)
          ..where((a) => a.userId.equals(clientUser)))
        .getSingle();
    expect(row.branchId, clientBranch);
    expect(row.roleId, isNull);
  });

  test('003 مضيف قديم بلا الحقلين ⇒ لا يمسح مجموعةً محلية؛ وروله null ⇒ يمسحها', () async {
    final clientRole = await mkBranchRole(cdb);
    await cdb.customStatement(
        'INSERT INTO user_branch_access (user_id, branch_id, role_id) '
        'VALUES ($clientUser, $clientBranch, $clientRole)');
    final legacy = {
      'userId': clientUser,
      'branchId': hostBranch,
      'branchGlobalId': 'gid-branch-x',
    };
    await UserBranchAccessSyncStrategy(cdb).syncFromJson({'user_branch_access': [legacy]});
    var row = await (cdb.select(cdb.userBranchAccess)..where((a) => a.userId.equals(clientUser)))
        .getSingle();
    expect(row.roleId, clientRole, reason: 'الحقلان غائبان ⇒ يبقى المحلي');

    await UserBranchAccessSyncStrategy(cdb).syncFromJson({
      'user_branch_access': [
        {...legacy, 'roleName': null, 'roleGlobalId': null}
      ]
    });
    row = await (cdb.select(cdb.userBranchAccess)..where((a) => a.userId.equals(clientUser)))
        .getSingle();
    expect(row.roleId, isNull, reason: 'المضيف يقول بلا مجموعة فرع ⇒ الدور العام');
  });
}
