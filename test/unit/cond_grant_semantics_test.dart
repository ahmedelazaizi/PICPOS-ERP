// اختبار توصيف: يثبّت السلوك الحالي لمعنى المنح المشروط وليس ما يُراد؛ يتغير بقرار موثّق فقط.
//
// الطبقة (أ): الواجهة/الخدمات المكتبية. كل حالة تُنشأ بدور حقيقي في SQLite
// بالذاكرة (`setRolePermissions` + `modes`) ثم تُسأل الدوال الفعلية:
//   * `userHasPermission`            (permissions_dao.dart:~270-324)
//   * `getUserPermissionCodes`       (permissions_dao.dart:329-400)
//   * `userGrantMode` / `userHasUnconditionalPermission` (permission_grant_mode.dart)
//   * `ManagerApprovalRules.canApprove` (manager_approval_rules.dart:12-25)
//   * `canOpenScreen` / `isConditional` (screen_access_resolver.dart:156-172)
//   * `PermissionEnforcer.requireCode` (permission_enforcer.dart:81-111)
// الرمزان التمثيليان: مالي `approve_journal`، وغير مالي `pos_discount`.
// "needsApproval" هنا = الدالة تُظهر علامة `cond:` فيطلب المستهلك موافقة.

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/navigation/screen_id.dart';
import 'package:picpos_erp/core/permissions/manager_approval_rules.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/core/permissions/screen_access_resolver.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/permission_grant_mode.dart';
import 'package:picpos_erp/services/permission_enforcer.dart';

const _fin = PermissionCodes.accountingJournalApprove; // approve_journal
const _non = PermissionCodes.posDiscount; // pos_discount

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  // ⚠️ لا `db.close()` — يعلّق في المنطقة الوهميّة (كما في الاختبارات القائمة).

  Future<int> permId(String code) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == code).id;

  /// مستخدمٌ بدورٍ يمنح [code] كاملاً أو مشروطاً أو لا يمنحه.
  Future<int> userWith(String code, String? mode) async {
    final roleId = await db.insertRole(name: 'role_${mode ?? 'none'}_$code');
    // دائماً صفٌّ لكودٍ آخر ليبقى الدور غير فارغ.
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
      username: 'u_${mode ?? 'none'}_$code',
      password: 'pw-${mode ?? 'none'}-$code-9Zq',
      displayName: 'u',
      roleId: roleId,
    );
  }

  for (final code in [_fin, _non]) {
    group('الواجهة المكتبية — $code', () {
      test('userHasPermission: كامل=true، مشروط=true، بلا منح=false', () async {
        final full = await userWith(code, PermissionCodes.grantAllow);
        final cond = await userWith(code, PermissionCodes.grantConditional);
        final none = await userWith(code, null);
        expect(await db.userHasPermission(full, code), isTrue);
        expect(await db.userHasPermission(cond, code), isTrue,
            reason: 'المشروط يُعدّ ممنوحاً في userHasPermission (allowed)');
        expect(await db.userHasPermission(none, code), isFalse);
      });

      test('getUserPermissionCodes: المشروط يحمل الكود والعلامة معاً', () async {
        final full = await userWith(code, PermissionCodes.grantAllow);
        final cond = await userWith(code, PermissionCodes.grantConditional);
        final none = await userWith(code, null);
        final f = await db.getUserPermissionCodes(full);
        final c = await db.getUserPermissionCodes(cond);
        final n = await db.getUserPermissionCodes(none);
        expect(f, contains(code));
        expect(PermissionCodes.isConditionalIn(f, code), isFalse);
        expect(c, containsAll([code, 'cond:$code']));
        expect(n, isNot(contains(code)));
        expect(PermissionCodes.isConditionalIn(n, code), isFalse);
        expect(isConditional(c, code), isTrue);
      });

      test('userGrantMode / userHasUnconditionalPermission', () async {
        final full = await userWith(code, PermissionCodes.grantAllow);
        final cond = await userWith(code, PermissionCodes.grantConditional);
        final none = await userWith(code, null);
        expect(await db.userGrantMode(full, code), PermissionCodes.grantAllow);
        expect(await db.userGrantMode(cond, code),
            PermissionCodes.grantConditional);
        expect(await db.userGrantMode(none, code), kGrantModeNone);
        expect(await db.userHasUnconditionalPermission(full, code), isTrue);
        expect(await db.userHasUnconditionalPermission(cond, code), isFalse,
            reason: 'needsApproval: المشروط لا يُحتسب بلا شرط');
        expect(await db.userHasUnconditionalPermission(none, code), isFalse);
      });

      test('PermissionEnforcer.requireCode: المشروط يمرّ بلا موافقة (allowed)',
          () async {
        final full = await userWith(code, PermissionCodes.grantAllow);
        final cond = await userWith(code, PermissionCodes.grantConditional);
        final none = await userWith(code, null);
        final enforcer = PermissionEnforcer(db.userHasPermission);
        await enforcer.requireCode(userId: full, code: code, what: 'x');
        // ⚠️ توصيف: خدمةُ الحارس تستعمل userHasPermission فيمرّ المشروط.
        await enforcer.requireCode(userId: cond, code: code, what: 'x');
        await expectLater(
          enforcer.requireCode(userId: none, code: code, what: 'x'),
          throwsA(isA<PermissionDeniedException>()),
        );
      });
    });
  }

  group('قاعدة الموافِق ManagerApprovalRules.canApprove', () {
    bool ok(List<String> approver) => ManagerApprovalRules.canApprove(
        approverId: 10, requesterId: 11, approverPermissions: approver, permission: _fin);

    test('كامل=يوافق، مشروط=لا يوافق، بلا منح=لا يوافق', () {
      expect(ok([_fin]), isTrue);
      expect(ok([_fin, 'cond:$_fin']), isFalse);
      expect(ok(const []), isFalse);
    });

    test('مدير النظام يوافق على غير الحرج حتى بعلامة مشروطة (تجاوزٌ بالقائمة)', () {
      expect(ok(['system_admin', 'cond:$_fin']), isTrue,
          reason: 'approve_journal ليس حرجاً: التجاوز يسبق فحص المشروط');
    });

    test('لا يوافق المستخدمُ على طلب نفسه ولو كان كاملاً', () {
      expect(
          ManagerApprovalRules.canApprove(
              approverId: 10, requesterId: 10, approverPermissions: [_fin], permission: _fin),
          isFalse);
    });
  });

  group('فتح الشاشة canOpenScreen', () {
    bool open(List<String> p) => canOpenScreen(p, ScreenId.tables,
        primaryCode: PermissionCodes.tablesView, bypass: false);

    test('كامل=يفتح، مشروط=يفتح (والموافقة عند الفعل)، بلا منح=لا يفتح', () {
      const c = PermissionCodes.tablesMerge;
      expect(open([c]), isTrue);
      expect(open([c, 'cond:$c']), isTrue);
      expect(isConditional([c, 'cond:$c'], c), isTrue);
      expect(isConditional([c], c), isFalse);
      expect(open(const []), isFalse);
    });

    test('علامةٌ مشروطة وحدَها (بلا الكود) لا تفتح الشاشة', () {
      expect(open(['cond:${PermissionCodes.tablesMerge}']), isFalse);
    });
  });
}
