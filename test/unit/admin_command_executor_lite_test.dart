// LITE-3d (د-4): منفّذ أوامر الإدارة على جهاز المكتب يرفض في «لايت» أوامر
// `leave.*` و`payroll.*` و`journal.*` برمز `edition_not_enabled` قبل فحص
// الصلاحية (حتى لمدير النظام) ويسجّلها في دفتر الأوامر رفضاً نهائياً؛ أوامر
// المرتجعات تمرّ؛ و«الكاملة» كما كانت.
import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/edition/edition_state.dart';
import 'package:picpos_erp/core/edition/license_claims.dart' show kEditionFull;
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_alerts.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';

import '../integration_devices/support/signed_admin_commands.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  AppDatabase? opened;
  late SignedAdminHarness phone;
  late AdminCommandExecutor executor;
  const gid = 'lite3d-user';
  var seq = 0;

  Future<int> permId(String code) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == code).id;

  /// [sysadmin]: دور «مدير النظام» النظامي؛ [grants]: منحٌ صريح كامل لأكواد الأوامر.
  Future<void> setUpUser({bool sysadmin = false, bool grants = true}) async {
    db = opened = AppDatabase.forTesting();
    await db.ensureRemoteCommandsSchema();
    await db.syncDefaultAccounts();
    final roleId = sysadmin
        ? await db.insertRole(name: 'مدير النظام', isSystemRole: true)
        : await db.insertRole(name: 'lite3d_role');
    final ids = <int>[];
    for (final code in [
      PermissionCodes.mobileAdminAccess,
      PermissionCodes.dashboardAccess,
      if (grants) ...[
        PermissionCodes.hrLeaveApprove,
        PermissionCodes.hrPayrollApprove,
        PermissionCodes.accountingJournalApprove,
        PermissionCodes.salesReturnApprove,
      ],
    ]) {
      ids.add(await permId(code));
    }
    await db.setRolePermissions(roleId, ids);
    final uid = await db.createUser(
      username: 'lite3d_user',
      password: 'lite3d-pw-4Rt',
      displayName: 'u',
      roleId: roleId,
    );
    await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [
      gid,
      uid,
    ]);
    await db.setSetting('mobile_admin_user_$gid', r'pbkdf2$120000$test$hash');
    await db.ensureReturnDraftsSchema();
    await db.customStatement(
      "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version) "
      "VALUES('sales','draft',9090,10,'lite3d-draft',0)",
    );
    final employee = await db
        .into(db.employees)
        .insert(EmployeesCompanion.insert(name: 'Lite3d employee'));
    await db.customStatement(
      "INSERT INTO hr_leave_requests(employee_id,leave_type_id,start_date,end_date,days,status,global_id,row_version) "
      "VALUES(?,1,1,2,1,'submitted','lite3d-leave',0)",
      [employee],
    );
    await db.customStatement(
      "INSERT INTO hr_payroll_runs(period_year,period_month,period_from,period_to,status,is_legacy,total_net,employee_count) "
      "VALUES(2026,11,1,2,'reviewed',0,50,1)",
    );
    phone = await SignedAdminHarness.create(userGlobalId: gid);
    await AdminRemoteCommandsSwitch.setEnabled(db, true);
    await phone.trust(db);
    executor = AdminCommandExecutor(db, null, phone.audienceProvider);
  }

  Future<Map<String, dynamic>> item(
    String type,
    Map<String, Object?> params, {
    String? label,
  }) => phone.relayItem(
    id: SignedAdminHarness.idFor(label ?? 'lite3d-${seq++}'),
    type: type,
    params: params,
    ev: 0,
  );

  Future<String> status(String sql) async =>
      '${(await db.customSelect(sql).getSingle()).data.values.first}';

  final blockedCases = <String, Map<String, Object?>>{
    'leave.approve': {'requestId': '1'},
    'leave.reject': {'requestId': '1', 'reason': 'x'},
    'payroll.approve': {'runId': '1'},
    'payroll.reject': {'runId': '1', 'reason': 'x'},
    'journal.approve': {'entryId': '999'},
    'journal.reject': {'entryId': '999', 'reason': 'x'},
  };

  setUp(() => EffectiveEdition.debugOverride = kEditionLite);
  tearDown(() async {
    EffectiveEdition.debugOverride = null;
    await opened?.close();
    opened = null;
  });

  test('الرمز النصي المحلي ثابتٌ', () {
    expect(kEditionNotEnabled, 'edition_not_enabled');
  });

  group('لايت', () {
    for (final entry in blockedCases.entries) {
      test('${entry.key}: يُرفض edition_not_enabled حتى لمدير النظام', () async {
        await setUpUser(sysadmin: true);
        final result = await executor.execute(await item(entry.key, entry.value));
        expect(result, {'status': 'rejected', 'reason': kEditionNotEnabled});
      });
    }

    test('الرفض يسبق فحص الصلاحية: بلا أي منح ⇒ edition_not_enabled لا permission_denied', () async {
      await setUpUser(grants: false);
      final result = await executor.execute(
        await item('payroll.approve', {'runId': '1'}),
      );
      expect(result, {'status': 'rejected', 'reason': kEditionNotEnabled});
    });

    test('أمر رواتب لا ينجح ولا يمسّ الصفوف (مدير نظام + منح كامل)', () async {
      await setUpUser(sysadmin: true);
      final result = await executor.execute(
        await item('payroll.approve', {'runId': '1'}),
      );
      expect(result['status'], 'rejected');
      expect(
        await status('SELECT status FROM hr_payroll_runs WHERE id = 1'),
        'reviewed',
      );
      final leave = await executor.execute(
        await item('leave.approve', {'requestId': '1'}),
      );
      expect(leave['reason'], kEditionNotEnabled);
      expect(
        await status('SELECT status FROM hr_leave_requests WHERE id = 1'),
        'submitted',
      );
    });

    test('يُسجَّل في الدفتر رفضاً نهائياً وفي سجل التدقيق', () async {
      await setUpUser(sysadmin: true);
      final cmd = await item('journal.approve', {'entryId': '999'});
      await executor.execute(cmd);
      final ledger = await db.remoteCommand(cmd['id'] as String);
      expect(ledger?['status'], 'rejected');
      expect(ledger?['rejection_reason'], kEditionNotEnabled);
      expect(ledger?['result_json'], contains(kEditionNotEnabled));
      final audits = await db
          .customSelect(
            'SELECT description FROM activity_logs WHERE action = ?',
            variables: [Variable<String>(AdminCommandAlerts.auditRejected)],
          )
          .get();
      expect(audits, hasLength(1));
      expect('${audits.single.data['description']}', contains(kEditionNotEnabled));
    });

    test('إعادة الأمر نفسه تعيد النتيجة المخزنة ولا سطر جديد في الدفتر', () async {
      await setUpUser(sysadmin: true);
      final cmd = await item('payroll.reject', {'runId': '1', 'reason': 'x'});
      final first = await executor.execute(cmd);
      final again = await executor.execute(cmd);
      expect(again, first);
      expect(
        int.parse(await status('SELECT COUNT(*) FROM remote_commands')),
        1,
      );
      // ولو صار الإصدار «كاملة» لاحقاً: النتيجة المخزنة نفسها، لا تنفيذ.
      EffectiveEdition.debugOverride = kEditionFull;
      expect(await executor.execute(cmd), first);
      expect(
        await status('SELECT status FROM hr_payroll_runs WHERE id = 1'),
        'reviewed',
      );
    });

    test('أوامر المرتجعات تمرّ', () async {
      await setUpUser(sysadmin: true);
      final result = await executor.execute(
        await item('reject.sales_return_draft', {'draftId': '1', 'reason': 'x'}),
      );
      expect(result['status'], 'done', reason: '$result');
      expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.rejected);
    });

    test('نوعٌ مجهول يبقى validation_failed (لا يتحوّل إلى edition_not_enabled)', () async {
      await setUpUser(sysadmin: true);
      final result = await executor.execute(await item('leaves.approve', {}));
      expect(result['reason'], 'validation_failed');
    });
  });

  group('كاملة (كما اليوم)', () {
    setUp(() => EffectiveEdition.debugOverride = kEditionFull);

    test('payroll.approve ينفَّذ لمنح كامل', () async {
      await setUpUser(sysadmin: true);
      final result = await executor.execute(
        await item('payroll.approve', {'runId': '1'}),
      );
      expect(result['reason'], isNot(kEditionNotEnabled));
      expect(result['reason'], isNot('permission_denied'), reason: '$result');
    });

    test('leave.approve / journal.approve يتجاوزان بوّابة الإصدار والصلاحية', () async {
      await setUpUser(sysadmin: true);
      final leave = await executor.execute(
        await item('leave.approve', {'requestId': '1'}),
      );
      expect(leave['reason'], isNot(kEditionNotEnabled), reason: '$leave');
      final journal = await executor.execute(
        await item('journal.approve', {'entryId': '999'}),
      );
      expect(journal, {'status': 'rejected', 'reason': 'not_found'});
    });

    test('بلا منح ⇒ permission_denied كما كان', () async {
      await setUpUser(grants: false);
      final result = await executor.execute(
        await item('payroll.approve', {'runId': '1'}),
      );
      expect(result, {'status': 'rejected', 'reason': 'permission_denied'});
    });
  });

  test('EditionState الافتراضي يحلّ إلى لايت في بناء PicPos (الحارس الطبيعي)', () {
    EffectiveEdition.debugOverride = null;
    expect(
      EffectiveEdition.resolve(entitlement: EditionState.current),
      kEditionLite,
    );
  });
}
