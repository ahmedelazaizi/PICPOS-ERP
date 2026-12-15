// اختبار توصيف: يثبّت المعنى الموحَّد للمنح المشروط (قرار 9-12-2026).
//
// الطبقة (ج): منفّذ أوامر الإدارة على سطح المكتب — `AdminCommandExecutor`
// (lib/services/admin_commands/admin_command_executor.dart): الدخولُ (الوصول
// للإدارة/اللوحة) يبقى `userHasPermission` (مشروط ⇒ يدخل)، وفحصُ **تنفيذ** الأمر
// عبر `userGrantMode`: كامل ⇒ يُنفَّذ، مشروط ⇒ `rejected/approval_required`
// (لا آلية موافقة عن بعد بعد)، بلا منح ⇒ `rejected/permission_denied`.
//
//   * مالي: `journal.approve` ⇒ approve_journal (مرجع غير موجود ⇒ not_found بعد
//     البوّابة، فيكفي ذلك دليلاً على المرور).
//   * غير مالي: `reject.sales_return_draft` ⇒ sales_return_approve (يُنفَّذ فعلاً).
//   * كل أوامر الإدارة العشرة: المشروط ⇒ approval_required والكامل يمرّ البوّابة.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';

import 'support/signed_admin_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // LITE-3d: أوامر leave/payroll/journal ترفضها «لايت»؛ هذا الملف يختبر سلوك «الكاملة».
  setUp(() {
    EffectiveEdition.debugOverride = 'full';
    addTearDown(() => EffectiveEdition.debugOverride = null);
  });
  late AppDatabase db;
  late SignedAdminHarness phone;
  late AdminCommandExecutor executor;
  const gid = 'cond-sem-user';

  Future<int> permId(String code) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == code).id;

  /// يهيّئ مستخدماً يملك [code] بالنمط [mode] (null = لا يملكه).
  Future<void> setUpUser(String code, String? mode,
      {String accessMode = PermissionCodes.grantAllow}) async {
    db = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    await db.syncDefaultAccounts();
    final roleId = await db.insertRole(name: 'cond_sem_role');
    final ids = <int>[];
    final modes = <int, String>{};
    for (final c in [PermissionCodes.mobileAdminAccess, PermissionCodes.dashboardAccess]) {
      final id = await permId(c);
      ids.add(id);
      modes[id] = c == PermissionCodes.mobileAdminAccess ? accessMode : PermissionCodes.grantAllow;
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

    test('منح مشروط: يُرفض approval_required (لا يمرّ البوّابة) ويُدوَّن الرفض', () async {
      await setUpUser(approveJournal, cond);
      expect(await run('journal.approve', journal()),
          {'status': 'rejected', 'reason': 'approval_required'});
      final rows = await db
          .customSelect("SELECT description FROM activity_logs WHERE action = 'remote_command_rejected'")
          .get();
      expect(rows, hasLength(1));
      expect('${rows.single.data['description']}', contains('approval_required'));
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

    test('منح مشروط: يُرفض approval_required والمسودّة كما هي', () async {
      await setUpUser(approveReturn, cond);
      expect(await run('reject.sales_return_draft', draft()),
          {'status': 'rejected', 'reason': 'approval_required'});
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);
    });

    test('بلا منح: permission_denied والمسودّة كما هي', () async {
      await setUpUser(approveReturn, null);
      expect(await run('reject.sales_return_draft', draft()),
          {'status': 'rejected', 'reason': 'permission_denied'});
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);
    });
  });

  // أوامر الإدارة العشرة (server/lib/src/service/admin_commands.dart:33-44).
  // المشروط ⇒ approval_required لكل نوع؛ الكامل ⇒ يتجاوز بوّابة الصلاحية.
  final ten = <String, (String, Map<String, Object?>)>{
    'approve.sales_return_draft': (PermissionCodes.salesReturnApprove, {'draftId': '1'}),
    'reject.sales_return_draft': (PermissionCodes.salesReturnApprove, {'draftId': '1', 'reason': 'x'}),
    'approve.purchase_return_draft': (PermissionCodes.purchasesReturnApprove, {'draftId': '1'}),
    'reject.purchase_return_draft': (PermissionCodes.purchasesReturnApprove, {'draftId': '1', 'reason': 'x'}),
    'leave.approve': (PermissionCodes.hrLeaveApprove, {'requestId': '1'}),
    'leave.reject': (PermissionCodes.hrLeaveApprove, {'requestId': '1', 'reason': 'x'}),
    'payroll.approve': (PermissionCodes.hrPayrollApprove, {'runId': '1'}),
    'payroll.reject': (PermissionCodes.hrPayrollApprove, {'runId': '1', 'reason': 'x'}),
    'journal.approve': (approveJournal, {'entryId': '999'}),
    'journal.reject': (approveJournal, {'entryId': '999', 'reason': 'x'}),
  };

  group('منفّذ الأوامر — كل الأوامر العشرة', () {
    for (final e in ten.entries) {
      final (code, params) = e.value;
      test('${e.key}: مشروط ⇒ approval_required', () async {
        await setUpUser(code, cond);
        expect(await run(e.key, params), {'status': 'rejected', 'reason': 'approval_required'});
      });
      test('${e.key}: كامل ⇒ يتجاوز بوّابة الصلاحية، وبلا منح ⇒ permission_denied', () async {
        await setUpUser(code, full);
        final granted = await run(e.key, params);
        expect(granted['reason'], isNot(anyOf('approval_required', 'permission_denied')),
            reason: '$granted');
        await setUpUser(code, null);
        expect(await run(e.key, params), {'status': 'rejected', 'reason': 'permission_denied'});
      });
    }
  });

  group('منفّذ الأوامر — الدخول لا يضيَّق', () {
    test('mobile_admin_access مشروطاً + كود الأمر كاملاً ⇒ يدخل ويمرّ البوّابة', () async {
      await setUpUser(approveJournal, full, accessMode: cond);
      expect(await run('journal.approve', journal()),
          {'status': 'rejected', 'reason': 'not_found'});
    });
  });
}