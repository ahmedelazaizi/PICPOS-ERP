// اختبار توصيف: يثبّت السلوك الحالي لمعنى المنح المشروط وليس ما يُراد؛ يتغير بقرار موثّق فقط.
//
// الطبقة (ج): منفّذ أوامر الإدارة على سطح المكتب — `AdminCommandExecutor`
// (lib/services/admin_commands/admin_command_executor.dart:208-222): يعيد
// الفحص بـ`db.userHasPermission(userId, _permissions[type])` فقط. الناتج:
// `rejected/permission_denied` = denied؛ أي نتيجة أخرى = عبر بوّابة الصلاحية.
// ⚠️ لا مسار «needsApproval» في هذه الطبقة: لا شيء فيها يقرأ `cond:`.
//
//   * مالي: `journal.approve` ⇒ approve_journal (مرجع غير موجود ⇒ not_found بعد
//     البوّابة، فيكفي ذلك دليلاً على المرور).
//   * غير مالي: `reject.sales_return_draft` ⇒ sales_return_approve (يُنفَّذ فعلاً).

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';

import 'support/signed_admin_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late SignedAdminHarness phone;
  late AdminCommandExecutor executor;
  const gid = 'cond-sem-user';

  Future<int> permId(String code) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == code).id;

  /// يهيّئ مستخدماً يملك [code] بالنمط [mode] (null = لا يملكه).
  Future<void> setUpUser(String code, String? mode) async {
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    await db.syncDefaultAccounts();
    final roleId = await db.insertRole(name: 'cond_sem_role');
    final ids = <int>[];
    final modes = <int, String>{};
    for (final c in [PermissionCodes.mobileAdminAccess, PermissionCodes.dashboardAccess]) {
      final id = await permId(c);
      ids.add(id);
      modes[id] = PermissionCodes.grantAllow;
    }
    if (mode != null) {
      final id = await permId(code);
      ids.add(id);
      modes[id] = mode;
    }
    await db.setRolePermissions(roleId, ids, modes: modes);
    final uid = await db.createUser(
        username: 'cond_sem', password: 'cond-sem-pw-4Rt', displayName: 'u', roleId: roleId);
    await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [gid, uid]);
    await db.setSetting('mobile_admin_user_$gid', r'pbkdf2$120000$test$hash');
    await db.ensureReturnDraftsSchema();
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version) "
      "VALUES('sales','draft',9090,10,'cond-sem-draft',0)",
    );
    phone = await SignedAdminHarness.create(userGlobalId: gid);
    await AdminRemoteCommandsSwitch.setEnabled(db, true);
    await phone.trust(db);
    executor = AdminCommandExecutor(db, null, phone.audienceProvider);
  }

  Future<Map<String, Object?>> run(String type, Map<String, Object?> params) async =>
      executor.execute(await phone.fromLegacy({
        'id': 'cond-sem-${type.hashCode}',
        'type': type,
        'params': params,
        'expectedVersion': 0,
        'user': {'globalId': gid, 'permissions': const []},
      }));

  Map<String, Object?> journal() => {'entryId': '999', 'reason': 'x'};
  Map<String, Object?> draft() => {'draftId': '1', 'reason': 'x'};

  const full = PermissionCodes.grantAllow;
  const cond = PermissionCodes.grantConditional;
  const approveJournal = PermissionCodes.accountingJournalApprove;
  const approveReturn = PermissionCodes.salesReturnApprove;

  group('منفّذ الأوامر — journal.approve (approve_journal)', () {
    test('منح كامل: يمرّ بوّابة الصلاحية (not_found لأن القيد وهمي)', () async {
      await setUpUser(approveJournal, full);
      expect(await run('journal.approve', journal()),
          {'status': 'rejected', 'reason': 'not_found'});
    });

    test('منح مشروط: النتيجة مطابقة للكامل — يمرّ بلا طلب موافقة', () async {
      await setUpUser(approveJournal, cond);
      expect(await run('journal.approve', journal()),
          {'status': 'rejected', 'reason': 'not_found'},
          reason: 'لو كانت permission_denied لكان المنفّذ يعدّ المشروط ممنوعاً');
    });

    test('بلا منح: permission_denied', () async {
      await setUpUser(approveJournal, null);
      expect(await run('journal.approve', journal()),
          {'status': 'rejected', 'reason': 'permission_denied'});
    });
  });

  group('منفّذ الأوامر — reject.sales_return_draft (sales_return_approve)', () {
    test('منح كامل: يُنفَّذ ويُرفض المسودّة', () async {
      await setUpUser(approveReturn, full);
      expect((await run('reject.sales_return_draft', draft()))['status'], 'done');
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.rejected);
    });

    test('منح مشروط: يُنفَّذ كالكامل تماماً (بلا موافقة مدير)', () async {
      await setUpUser(approveReturn, cond);
      expect((await run('reject.sales_return_draft', draft()))['status'], 'done');
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.rejected);
    });

    test('بلا منح: permission_denied والمسودّة كما هي', () async {
      await setUpUser(approveReturn, null);
      expect(await run('reject.sales_return_draft', draft()),
          {'status': 'rejected', 'reason': 'permission_denied'});
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);
    });
  });
}
