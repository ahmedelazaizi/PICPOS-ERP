// اختبار توصيف: يثبّت المعنى الموحَّد للمنح المشروط (قرار 9-12-2026).
//
// DEFECT-306 — المخفِّفات في مسار «اعتماد/رفض من تطبيق الإدارة عبر السحابة» عند
// منفّذ الأوامر على سطح المكتب (`AdminCommandExecutor`،
// lib/services/admin_commands/admin_command_executor.dart). بعد القرار: المنح
// المشروط يُرفض عند بوّابة الصلاحية بـ`approval_required` قبل أي مخفِّف (انظر
// `condRefused`)، والمخفِّفات أدناه تُقاس للمنح الكامل. تُقاس الأجهزة (أ) كما كانت:
//   (أ) الجهاز الموثوق: غير مقترن/موقوف/مفتاح غير مثبّت/مستخدم آخر/مفتاح الإيقاف/PIN قديم.
//   (ب) منع الصانع من اعتماد عمله: القيد (`accounting_dao_writes.dart:1743-1754`)؛
//       مسودّة المرتجع والإجازة والمسيّر (لا فحص في المنفّذ).
//   (ج) حدّ المبلغ / نوع القيد / مراجعو القيود وقاعدة SoD.
//   (د) ما يُكتب في سجل التدقيق (`activity_logs`).
// الناتج في كل حالة: done = نُفِّذ، rejected/<reason> = رُفض برمز السبب
// (`approval_required` = مشروط بلا آلية موافقة عن بعد).

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/edition/effective_edition.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/domain/entities/accounting_entities.dart';
import 'package:picpos_erp/domain/models/hr_leave.dart';
import 'package:picpos_erp/domain/models/hr_payroll.dart';
import 'package:picpos_erp/domain/models/return_draft.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_envelope_verifier.dart';
import 'package:picpos_erp/services/admin_commands/admin_command_executor.dart';
import 'package:picpos_erp/services/admin_commands/admin_device_keys.dart';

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
  late int approverId;
  late int otherId;
  late int accountId;
  var opened = false;
  const gid = 'cond-mit-user';

  const full = PermissionCodes.grantAllow;
  const cond = PermissionCodes.grantConditional;
  const modes = {'full': full, 'cond': cond};

  tearDown(() async {
    if (opened) await db.close();
    opened = false;
  });

  Future<int> permId(String code) async =>
      (await db.getAllPermissions()).firstWhere((p) => p.code == code).id;

  /// مستخدم يملك [codes] بالنمط [mode]، مع شروط الدخول للإدارة، وجهاز موثوق.
  Future<void> world(
    String mode,
    List<String> codes, {
    bool trust = true,
    bool enabled = true,
  }) async {
    db = AppDatabase.forTesting();
    opened = true;
    await db.ensureRemoteCommandsSchema();
    await db.syncDefaultAccounts();
    final roleId = await db.insertRole(name: 'cond_mit_role');
    final ids = <int>[];
    final granted = <int, String>{};
    for (final c in [PermissionCodes.mobileAdminAccess, PermissionCodes.dashboardAccess]) {
      final id = await permId(c);
      ids.add(id);
      granted[id] = full;
    }
    for (final c in codes) {
      final id = await permId(c);
      ids.add(id);
      granted[id] = mode;
    }
    await db.setRolePermissions(roleId, ids, modes: granted);
    approverId = await db.createUser(
        username: 'cond_mit', password: 'cond-mit-pw-4Rt', displayName: 'approver', roleId: roleId);
    otherId = await db.createUser(
        username: 'cond_mit_maker', password: 'cond-mit-mk-9Qz', displayName: 'maker', roleId: roleId);
    await db.customStatement('UPDATE users SET global_id = ? WHERE id = ?', [gid, approverId]);
    await db.setSetting('mobile_admin_user_$gid', r'pbkdf2$120000$test$hash');
    accountId = (await db.select(db.accounts).get()).firstWhere((a) => a.accountNature != 'view').id;
    phone = await SignedAdminHarness.create(userGlobalId: gid);
    await AdminRemoteCommandsSwitch.setEnabled(db, enabled);
    if (trust) await phone.trust(db);
    executor = AdminCommandExecutor(db, null, phone.audienceProvider);
  }

  Future<Map<String, Object?>> send(
    String label,
    String type,
    Map<String, Object?> params, {
    int ev = 0,
  }) async => executor.execute(await phone.fromLegacy({
    'id': 'cond-mit-$label',
    'type': type,
    'params': params,
    'expectedVersion': ev,
    'user': {'globalId': gid, 'permissions': const []},
  }));

  Future<int> draftEntry({int? createdBy, double amount = 10, String? refType}) =>
      db.createDraftJournalEntry(
        description: 'cond mitigation probe',
        date: DateTime.now(),
        createdBy: createdBy,
        referenceType: refType,
        lines: [
          JournalLine(accountId: accountId, debit: amount),
          JournalLine(accountId: accountId, credit: amount),
        ],
      );

  Future<int> rowVersion(String table, int id) async => ((await db
          .customSelect('SELECT row_version FROM $table WHERE id=?', variables: [Variable<int>(id)])
          .getSingle())
      .data['row_version'] as num).toInt();

  Future<Map<String, Object?>> entryRow(int id) async => (await db
          .customSelect('SELECT status, is_posted, approved_by, rejected_by FROM journal_entries WHERE id=?',
              variables: [Variable<int>(id)])
          .getSingle())
      .data;

  bool posted(Map<String, Object?> row) => row['is_posted'] == true || row['is_posted'] == 1;

  Future<List<Map<String, Object?>>> audit() async => [
        for (final r in await db.customSelect(
          "SELECT user_id, user_name, action, description FROM activity_logs WHERE action IN "
          "('remote_command_executed','remote_command_rejected','journal_entry_approved',"
          "'journal_entry_rejected','remote_approval_rejected') ORDER BY id",
        ).get())
          r.data,
      ];

  List<String> actions(List<Map<String, Object?>> rows) => [for (final r in rows) '${r['action']}'];

  const approveJournal = PermissionCodes.accountingJournalApprove;

  /// قرار 9-12-2026: صاحبُ المنح المشروط يُرفض أمرُه عند البوّابة بـ`approval_required`
  /// **قبل** أي مخفِّف (صانع/حدّ)، ويُدوَّن الرفض مع المستخدم والجهاز ولا أثر للأمر.
  /// يُرجع true إن كان [mode] مشروطاً (فيُنهي الاختبارُ هنا)، وإلا false (الكامل: يكمل).
  Future<bool> condRefused(
    String mode,
    String label,
    String type,
    Map<String, Object?> params, {
    int ev = 0,
  }) async {
    if (mode != cond) return false;
    expect(await send(label, type, params, ev: ev),
        {'status': 'rejected', 'reason': 'approval_required'});
    final rows = await audit();
    expect(actions(rows), ['remote_command_rejected'], reason: 'لا أثرَ سوى سطر الرفض');
    expect('${rows.single['description']}',
        allOf(contains('approval_required'), contains('phone-s5')));
    expect(rows.single['user_id'], approverId);
    return true;
  }

  for (final entry in modes.entries) {
    final label = entry.key;
    final mode = entry.value;

    group('(ب) journal.approve — منع الصانع [$label]', () {
      test('① قيد أنشأه غيرُه ⇒ done، ويُدوَّن المعتمِد والجهاز في سجلَّين', () async {
        await world(mode, [approveJournal]);
        final id = await draftEntry(createdBy: otherId);
        if (await condRefused(mode, 'a1', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id))) {
          expect(posted(await entryRow(id)), isFalse, reason: 'المشروط لا يُرحِّل');
          return;
        }
        final result = await send('a1', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id));
        expect(result['status'], 'done');
        final row = await entryRow(id);
        expect(posted(row), isTrue);
        expect(row['approved_by'], approverId);
        final rows = await audit();
        expect(actions(rows), containsAll(['journal_entry_approved', 'remote_command_executed']));
        final dao = rows.firstWhere((r) => r['action'] == 'journal_entry_approved');
        expect(dao['user_name'], 'user:$approverId');
        expect('${dao['description']}', isNot(contains('phone-s5')),
            reason: 'سطر القيد لا يحمل الجهاز');
        final cmd = rows.firstWhere((r) => r['action'] == 'remote_command_executed');
        expect(cmd['user_id'], approverId);
        expect('${cmd['description']}', allOf(contains('phone-s5'), contains('بصمة المفتاح')));
      });

      test('② قيد أنشأه المعتمِد نفسُه ⇒ rejected/maker_checker (المخفِّف الفعلي)', () async {
        await world(mode, [approveJournal]);
        final id = await draftEntry(createdBy: approverId);
        if (await condRefused(mode, 'a2', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id))) {
          expect(posted(await entryRow(id)), isFalse);
          return;
        }
        final result = await send('a2', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id));
        expect(result, {'status': 'rejected', 'reason': 'maker_checker'});
        expect(posted(await entryRow(id)), isFalse);
        final rows = await audit();
        expect(actions(rows), ['remote_command_rejected'],
            reason: 'لا سطر journal_entry_approved؛ يُدوَّن الرفض مع المستخدم والجهاز');
        expect('${rows.single['description']}', allOf(contains('maker_checker'), contains('phone-s5')));
        expect(rows.single['user_id'], approverId);
      });

      test('②-ب قيد بلا منشئ (created_by = NULL) ⇒ done: الفحص لا يمنع ما لا يُثبَت منشئه', () async {
        await world(mode, [approveJournal]);
        final id = await draftEntry();
        if (await condRefused(mode, 'a2b', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id))) {
          expect(posted(await entryRow(id)), isFalse);
          return;
        }
        final result = await send('a2b', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id));
        expect(result['status'], 'done');
        expect(posted(await entryRow(id)), isTrue);
      });

      test('④ مبلغ ضخم ونوع مرجع مختلف ⇒ done: لا حدّ مبلغ ولا نوع يتطلّب مراجعاً', () async {
        await world(mode, [approveJournal]);
        final id = await draftEntry(createdBy: otherId, amount: 1000000000, refType: 'adjustment');
        if (await condRefused(mode, 'a4', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id))) {
          expect(posted(await entryRow(id)), isFalse);
          return;
        }
        final result = await send('a4', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id));
        expect(result['status'], 'done');
        expect(posted(await entryRow(id)), isTrue);
      });

      test('journal.reject: صانعٌ ⇒ maker_checker؛ غيرُه ⇒ done', () async {
        await world(mode, [approveJournal]);
        final own = await draftEntry(createdBy: approverId);
        final foreign = await draftEntry(createdBy: otherId);
        if (mode == cond) {
          // الرفض عند البوّابة لكلٍّ من الصانع وغيره؛ لا أثر على أيٍّ منهما.
          for (final (label, id) in [('r1', own), ('r2', foreign)]) {
            expect(
              await send(label, 'journal.reject', {'entryId': '$id', 'reason': 'x'},
                  ev: await rowVersion('journal_entries', id)),
              {'status': 'rejected', 'reason': 'approval_required'},
            );
            expect((await entryRow(id))['status'], isNot('rejected'));
          }
          expect(actions(await audit()), ['remote_command_rejected', 'remote_command_rejected']);
          return;
        }
        expect(
          await send('r1', 'journal.reject', {'entryId': '$own', 'reason': 'x'},
              ev: await rowVersion('journal_entries', own)),
          {'status': 'rejected', 'reason': 'maker_checker'},
        );
        expect(
          (await send('r2', 'journal.reject', {'entryId': '$foreign', 'reason': 'x'},
              ev: await rowVersion('journal_entries', foreign)))['status'],
          'done',
        );
        expect((await entryRow(own))['status'], isNot('rejected'));
        expect((await entryRow(foreign))['status'], 'rejected');
      });
    });

    group('(ب) أوامر أخرى — لا فحص صانع في المنفّذ [$label]', () {
      test('reject.sales_return_draft: مسودّة المعتمِد نفسِه ⇒ done (لا maker-checker)', () async {
        await world(mode, [PermissionCodes.salesReturnApprove]);
        await db.ensureReturnDraftsSchema();
        await db.customStatement(
          "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version,user_id) "
          "VALUES('sales','draft',9201,10,'cond-mit-own',0,?)",
          [approverId],
        );
        await db.customStatement(
          "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version,user_id) "
          "VALUES('sales','draft',9202,10,'cond-mit-foreign',0,?)",
          [otherId],
        );
        if (mode == cond) {
          for (final (label, id) in [('d1', '1'), ('d2', '2')]) {
            expect(await send(label, 'reject.sales_return_draft', {'draftId': id, 'reason': 'x'}),
                {'status': 'rejected', 'reason': 'approval_required'});
          }
          expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.draft);
          expect((await db.getReturnDraft(2))?.status, ReturnRecordStatus.draft);
          expect(actions(await audit()), ['remote_command_rejected', 'remote_command_rejected']);
          return;
        }
        expect((await send('d1', 'reject.sales_return_draft', {'draftId': '1', 'reason': 'x'}))['status'], 'done');
        expect((await send('d2', 'reject.sales_return_draft', {'draftId': '2', 'reason': 'x'}))['status'], 'done');
        expect((await db.getReturnDraft(1))?.status, ReturnRecordStatus.rejected);
        expect((await db.getReturnDraft(2))?.status, ReturnRecordStatus.rejected);
        final rows = await audit();
        expect(actions(rows).where((a) => a == 'remote_command_executed').length, 2);
        expect(actions(rows), contains('remote_approval_rejected'));
        expect('${rows.firstWhere((r) => r['action'] == 'remote_approval_rejected')['user_name']}', 'approver');
      });

      test('approve.sales_return_draft: مسودّة المعتمِد نفسِه تمرّ كل البوّابات (تتوقّف عند الفاتورة الوهمية)', () async {
        await world(mode, [PermissionCodes.salesReturnApprove]);
        await db.ensureReturnDraftsSchema();
        await db.customStatement(
          "INSERT INTO return_drafts(kind,status,original_invoice_id,total,global_id,row_version,user_id) "
          "VALUES('sales','draft',9203,10,'cond-mit-own-a',0,?)",
          [approverId],
        );
        expect(await send('d3', 'approve.sales_return_draft', {'draftId': '1'}),
            {'status': 'rejected', 'reason': mode == cond ? 'approval_required' : 'not_found'},
            reason: 'not_found = بعد بوّابة الصلاحية والصانع؛ لا رمز maker_checker');
      });

      test('leave.reject: طلب إجازة الموظف المرتبط بالمعتمِد نفسِه ⇒ done (قرار ذاتي)', () async {
        await world(mode, [PermissionCodes.hrLeaveApprove]);
        final emp = await db.into(db.employees).insert(EmployeesCompanion.insert(name: 'self employee'));
        await db.customStatement('UPDATE employees SET user_id = ? WHERE id = ?', [approverId, emp]);
        await db.customStatement(
          "INSERT INTO hr_leave_requests(employee_id,leave_type_id,start_date,end_date,days,status,global_id,row_version) "
          "VALUES(?,1,1,2,1,'submitted','cond-mit-leave',0)",
          [emp],
        );
        final leave = await send('l1', 'leave.reject', {'requestId': '1', 'reason': 'x'});
        if (mode == cond) {
          expect(leave, {'status': 'rejected', 'reason': 'approval_required'});
          expect((await db.getLeaveRequest(1)).status, isNot(LeaveRequestStatus.rejected));
          return;
        }
        expect(leave['status'], 'done');
        expect((await db.getLeaveRequest(1)).status, LeaveRequestStatus.rejected);
      });

      test('payroll.reject: مسيّر أنشأه/راجعه المعتمِد نفسُه ⇒ done (لا maker-checker)', () async {
        await world(mode, [PermissionCodes.hrPayrollApprove]);
        await db.customStatement(
          "INSERT INTO hr_payroll_runs(period_year,period_month,period_from,period_to,status,is_legacy,total_net,employee_count,created_by,reviewed_by) "
          "VALUES(2026,11,1,2,'reviewed',0,50,1,?,?)",
          [approverId, approverId],
        );
        final run = await send('p1', 'payroll.reject', {'runId': '1', 'reason': 'x'});
        if (mode == cond) {
          expect(run, {'status': 'rejected', 'reason': 'approval_required'});
          expect((await db.getPayrollRun(1)).status, isNot(PayrollRunStatus.rejected));
          return;
        }
        expect(run['status'], 'done');
        expect((await db.getPayrollRun(1)).status, PayrollRunStatus.rejected);
      });
    });

    group('(أ) الجهاز الموثوق — journal.approve لقيد أنشأه غيرُه [$label]', () {
      Future<int> foreignEntry() => draftEntry(createdBy: otherId);

      test('③-أ جهاز غير مقترن/لم تُؤكَّد بصمته ⇒ device_key_unverified، والتدقيق بلا نسب مستخدم', () async {
        await world(mode, [approveJournal], trust: false);
        final id = await foreignEntry();
        final result = await send('v1', 'journal.approve', {'entryId': '$id'});
        expect(result, {'status': 'rejected', 'reason': 'device_key_unverified'});
        expect(posted(await entryRow(id)), isFalse);
        final rows = await audit();
        expect(actions(rows), ['remote_command_rejected']);
        expect(rows.single['user_name'], 'system');
        expect(rows.single['user_id'], isNull);
        expect('${rows.single['description']}', contains('ادعاء غير موثَّق للمستخدم $gid'));
      });

      test('③-ب جهاز موقوف محلياً ⇒ device_revoked', () async {
        await world(mode, [approveJournal]);
        await AdminDeviceKeys(db).revokeLocally(phone.deviceId);
        final id = await foreignEntry();
        final result = await send('v2', 'journal.approve', {'entryId': '$id'});
        expect(result, {'status': 'rejected', 'reason': 'device_revoked'});
        expect(posted(await entryRow(id)), isFalse);
        expect(actions(await audit()), ['remote_command_rejected']);
      });

      test('③-ج معرّف جهاز غير مسجّل في السجل المحلي ⇒ device_key_unverified', () async {
        await world(mode, [approveJournal]);
        final id = await foreignEntry();
        final item = await phone.relayItem(
          id: SignedAdminHarness.idFor('v3'),
          type: 'journal.approve',
          params: {'entryId': '$id'},
          ev: 0,
          did: 'phone-unknown',
        );
        expect(await executor.execute(item), {'status': 'rejected', 'reason': 'device_key_unverified'});
        expect(posted(await entryRow(id)), isFalse);
      });

      test('③-د جهاز موثوق بمفتاح مختلف يوقّع (انتحال) ⇒ signature_invalid', () async {
        await world(mode, [approveJournal]);
        final id = await foreignEntry();
        final attacker = await SignedAdminHarness.create(userGlobalId: gid, phoneSeed: 99);
        final item = await phone.relayItem(
          id: SignedAdminHarness.idFor('v4'),
          type: 'journal.approve',
          params: {'entryId': '$id'},
          ev: 0,
          signer: attacker.phone,
        );
        expect(await executor.execute(item), {'status': 'rejected', 'reason': 'signature_invalid'});
        expect(posted(await entryRow(id)), isFalse);
      });

      test('③-هـ جهاز مقترن بمستخدم والأمر باسم مستخدم آخر ⇒ يُرفض ولا يُنفَّذ', () async {
        await world(mode, [approveJournal]);
        final id = await foreignEntry();
        final item = await phone.relayItem(
          id: SignedAdminHarness.idFor('v5'),
          type: 'journal.approve',
          params: {'entryId': '$id'},
          ev: 0,
          uid: 'cond-mit-someone-else',
        );
        final result = await executor.execute(item);
        expect(result['status'], 'rejected');
        expect(result['reason'], 'user_mismatch', reason: '$result');
        expect(posted(await entryRow(id)), isFalse);
      });

      test('③-و مفتاح الإيقاف المحلي مطفأ ⇒ remote_commands_disabled', () async {
        await world(mode, [approveJournal], enabled: false);
        final id = await foreignEntry();
        final result = await send('v6', 'journal.approve', {'entryId': '$id'});
        expect(result, {'status': 'rejected', 'reason': 'remote_commands_disabled'});
        expect(posted(await entryRow(id)), isFalse);
      });

      test('③-ز PIN قديم (pinAt قبل iat بأكثر من 5 دقائق) ⇒ pin_required', () async {
        await world(mode, [approveJournal]);
        final id = await foreignEntry();
        final now = DateTime.now().millisecondsSinceEpoch;
        final item = await phone.relayItem(
          id: SignedAdminHarness.idFor('v7'),
          type: 'journal.approve',
          params: {'entryId': '$id'},
          ev: 0,
          iat: now,
          pinAt: now - 10 * 60 * 1000,
        );
        expect(await executor.execute(item), {'status': 'rejected', 'reason': 'pin_required'});
        expect(posted(await entryRow(id)), isFalse);
      });

      test('③-ح جهاز موثوق + مستخدم صحيح ⇒ الكامل done، والمشروط approval_required (الجهاز شرطٌ لا يكفي)', () async {
        await world(mode, [approveJournal]);
        final id = await foreignEntry();
        final result = await send('v8', 'journal.approve', {'entryId': '$id'},
            ev: await rowVersion('journal_entries', id));
        expect(result, mode == cond
            ? {'status': 'rejected', 'reason': 'approval_required'}
            : containsPair('status', 'done'));
        expect(posted(await entryRow(id)), mode != cond);
      });
    });
  }

  group('الخط الأساس: بلا منح ⇒ permission_denied ولو الجهاز موثوق', () {
    test('journal.approve بلا approve_journal', () async {
      await world(full, []);
      final id = await draftEntry(createdBy: otherId);
      expect(await send('n1', 'journal.approve', {'entryId': '$id'}),
          {'status': 'rejected', 'reason': 'permission_denied'});
      expect(posted(await entryRow(id)), isFalse);
      final rows = await audit();
      expect(actions(rows), ['remote_command_rejected']);
      expect(rows.single['user_id'], approverId);
    });
  });

  group('(ج) فصل المهام SoD ومراجعو القيود', () {
    test('قاعدة create_journal↔approve_journal لا تُفرَض: لا رمز create_journal أصلاً ولا مستدعٍ عند الاعتماد', () async {
      await world(cond, [approveJournal]);
      final codes = [for (final p in await db.getAllPermissions()) p.code];
      expect(codes, isNot(contains('create_journal')), reason: 'رمز القاعدة غير موجود في جدول الصلاحيات');
      expect(await db.checkSodViolations(approverId), isEmpty, reason: 'قبل البذر');
      await db.seedDefaultSodConflicts();
      expect(await db.getActiveSodConflicts(), isNotEmpty);
      expect(await db.checkSodViolations(approverId), isEmpty, reason: 'بعد البذر لا تطابق: الرمز غائب');
    });

    test('حتى لو وُجد تعارض مُفعَّل، الاعتماد من الهاتف (منحٌ كامل) لا يقرؤه (done)', () async {
      await world(full, [approveJournal]);
      await db.seedDefaultSodConflicts();
      final id = await draftEntry(createdBy: otherId);
      final result = await send('s1', 'journal.approve', {'entryId': '$id'},
          ev: await rowVersion('journal_entries', id));
      expect(result['status'], 'done');
      expect(await db.getSodViolationReport(), isEmpty, reason: 'لا يُسجَّل أي انتهاك عند الاعتماد');
    });
  });
}
