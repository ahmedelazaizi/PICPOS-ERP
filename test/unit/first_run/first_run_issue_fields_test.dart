// خريطة «سبب المنع ← الحقل المسؤول» (WIZ-2 / T2): كلُّ قيمةٍ من `FirstRunIssue`
// لها حقلٌ ثابتٌ أو صفٌّ محسوبٌ أو سببٌ موثَّقٌ لعدم الحقل، والمفاتيحُ موجودةٌ
// فعلاً في مصدر الخطوات، والصفوفُ المحسوبةُ تطابق ما يعيده `validateStep`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_packs.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_steps.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_validation.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_issue_fields.dart';

FirstRunDraft _hq() => const FirstRunDraft(draftId: 'h', path: FirstRunPath.hq)
    .copyWith(
      companyName: 'شركة',
      currency: 'JOD',
      branchName: 'الرئيسي',
      warehouseName: 'المخزن',
      branches: const [
        FirstRunBranchRow(code: 'AMM', name: 'عمّان'),
        FirstRunBranchRow(code: 'IRB', name: 'إربد'),
      ],
    );

const _admin = FirstRunSecrets(
  adminPassword: 'S3cretPass',
  adminPasswordConfirm: 'S3cretPass',
  developerPassword: 'dev1',
  developerPasswordConfirm: 'dev1',
);

FirstRunUserRow _u(int row,
        {String name = 'س',
        String? username,
        int? role = 2,
        String scope = 'AMM'}) =>
    FirstRunUserRow(
      name: name,
      username: username ?? 'u$row',
      roleId: role,
      scope: scope,
      rowId: row,
    );

/// يفحص أنّ `validateStep` يعيد [issue] وأنّ الحقل المسؤول هو [key].
void _expectField(
  FirstRunStep step,
  FirstRunDraft d,
  FirstRunSecrets s,
  FirstRunIssue issue,
  String? key,
) {
  expect(validateStep(step, d, s), issue);
  expect(firstRunIssueFieldKey(issue, d, s), key);
}

void main() {
  group('الاكتمال', () {
    test('كلُّ FirstRunIssue في فئةٍ واحدةٍ بالضبط (حقلٌ ثابت/صفٌّ/لا حقلَ بسببٍ)',
        () {
      for (final issue in FirstRunIssue.values) {
        final inFixed = kFirstRunIssueFieldKeys.containsKey(issue);
        final inRow = kFirstRunRowIssues.contains(issue);
        final inNone = kFirstRunIssueNoField.containsKey(issue);
        expect([inFixed, inRow, inNone].where((x) => x).length, 1,
            reason: '$issue يجب أن يكون في فئةٍ واحدةٍ فقط');
        if (inNone) {
          expect(kFirstRunIssueNoField[issue]!.trim().length, greaterThan(15),
              reason: 'سببُ عدم الحقل لـ$issue يجب أن يكون موثَّقاً');
        }
      }
    });

    test('لا مفاتيحَ في الخرائط لقيمٍ غير موجودة، ولا مفتاحٌ فارغ', () {
      final all = FirstRunIssue.values.toSet();
      expect(all.containsAll(kFirstRunIssueFieldKeys.keys), isTrue);
      expect(all.containsAll(kFirstRunRowIssues), isTrue);
      expect(all.containsAll(kFirstRunIssueNoField.keys), isTrue);
      for (final k in kFirstRunIssueFieldKeys.values) {
        expect(k, startsWith('first_run_'));
      }
    });

    test('كلُّ مفتاحٍ ثابتٍ موجودٌ حرفياً في مصدر الخطوات', () {
      final dir = Directory('lib/presentation/screens/first_run/steps');
      final source = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map((f) => f.readAsStringSync())
          .join('\n');
      for (final e in kFirstRunIssueFieldKeys.entries) {
        // بطاقتا العملة تُبنيان بمفتاحٍ مركَّب لكلّ رمز: Key('first_run_currency_${c.code}').
        final isCurrency = e.value == 'first_run_currency_JOD';
        expect(
          isCurrency
              ? source.contains("Key('first_run_currency_\${")
              : source.contains("Key('${e.value}')"),
          isTrue,
          reason: '${e.key} ← ${e.value} غير موجود في الخطوات',
        );
      }
    });

    test('مفاتيحُ الصفوف المحسوبة موجودةٌ في مصدر الخطوات بصيغتها', () {
      final dir = Directory('lib/presentation/screens/first_run/steps');
      final source = dir
          .listSync()
          .whereType<File>()
          .map((f) => f.readAsStringSync())
          .join('\n');
      for (final prefix in [
        'first_run_branch_code',
        'first_run_hq_branch_code_',
        'first_run_hq_branch_name_',
        'first_run_hq_user_name_',
        'first_run_hq_user_username_',
        'first_run_hq_user_role_',
        'first_run_hq_user_scope_',
        'first_run_hq_user_password_',
      ]) {
        expect(source.contains(prefix), isTrue, reason: prefix);
      }
    });
  });

  group('الحقول الثابتة تُطابق validateStep', () {
    test('الشركة', () {
      final d = _hq();
      const s = FirstRunSecrets();
      _expectField(FirstRunStep.company, d.copyWith(companyName: ' '), s,
          FirstRunIssue.companyNameRequired, 'first_run_company_name');
      _expectField(FirstRunStep.company, d.copyWith(currency: ''), s,
          FirstRunIssue.currencyRequired, 'first_run_currency_JOD');
      _expectField(FirstRunStep.company, d.copyWith(fiscalYear: 1999), s,
          FirstRunIssue.fiscalYearInvalid, 'first_run_fiscal_year');
      _expectField(FirstRunStep.company, d.copyWith(branchName: ''), s,
          FirstRunIssue.branchNameRequired, 'first_run_branch_name');
      _expectField(FirstRunStep.company, d.copyWith(warehouseName: ''), s,
          FirstRunIssue.warehouseRequired, 'first_run_warehouse_name');
      // لا حقلَ لعملةٍ غير مدعومة.
      expect(validateStep(FirstRunStep.company, d.copyWith(currency: 'USD'), s),
          FirstRunIssue.currencyUnsupported);
      expect(
          firstRunIssueFieldKey(FirstRunIssue.currencyUnsupported, d, s), isNull);
    });

    test('المسؤول والمطوّر', () {
      final d = _hq();
      _expectField(FirstRunStep.users, d,
          _admin.copyWith(adminPassword: 'abc', adminPasswordConfirm: 'abc'),
          FirstRunIssue.adminPasswordShort, 'first_run_admin_password');
      _expectField(FirstRunStep.users, d,
          _admin.copyWith(adminPasswordConfirm: 'Other#Pass1'),
          FirstRunIssue.adminPasswordMismatch, 'first_run_admin_password_confirm');
      _expectField(FirstRunStep.users, d,
          _admin.copyWith(developerPassword: 'a', developerPasswordConfirm: 'a'),
          FirstRunIssue.developerPasswordShort, 'first_run_dev_password');
      _expectField(FirstRunStep.users, d,
          _admin.copyWith(developerPasswordConfirm: 'zzzz'),
          FirstRunIssue.developerPasswordMismatch,
          'first_run_dev_password_confirm');
      _expectField(FirstRunStep.users, d.copyWith(offlineDays: 5), _admin,
          FirstRunIssue.offlineDaysInvalid, 'first_run_offline_days');
    });

    test('PostgreSQL والربط والمزامنة والتجهيز', () {
      final d = _hq();
      const s = FirstRunSecrets();
      _expectField(FirstRunStep.storage, d.copyWith(pgHost: ''), s,
          FirstRunIssue.pgHostRequired, 'first_run_pg_host');
      _expectField(FirstRunStep.storage, d.copyWith(pgPort: 'x'), s,
          FirstRunIssue.pgPortInvalid, 'first_run_pg_port');
      _expectField(FirstRunStep.storage, d.copyWith(pgDatabase: ''), s,
          FirstRunIssue.pgDatabaseRequired, 'first_run_pg_database');
      _expectField(FirstRunStep.storage, d.copyWith(pgUser: ''), s,
          FirstRunIssue.pgUserRequired, 'first_run_pg_user');
      _expectField(FirstRunStep.storage, d, s,
          FirstRunIssue.serverNotProvisioned, 'first_run_pg_provision');
      final b = const FirstRunDraft(draftId: 'b', path: FirstRunPath.branch);
      _expectField(FirstRunStep.storage, b, s,
          FirstRunIssue.storageNotChecked, 'first_run_storage_recheck');
      _expectField(FirstRunStep.link, b.copyWith(endpoint: ''), s,
          FirstRunIssue.endpointRequired, 'first_run_link_endpoint');
      _expectField(FirstRunStep.link, b.copyWith(endpoint: 'h', port: '0'), s,
          FirstRunIssue.portInvalid, 'first_run_link_port');
      _expectField(FirstRunStep.link, b.copyWith(endpoint: 'h', deviceName: ''), s,
          FirstRunIssue.deviceNameRequired, 'first_run_link_device');
      _expectField(
          FirstRunStep.link,
          b.copyWith(endpoint: 'h', deviceName: 'p'),
          s,
          FirstRunIssue.linkNotVerified,
          'first_run_link_connect');
      _expectField(FirstRunStep.firstSync, b, s,
          FirstRunIssue.firstSyncPending, 'first_run_sync_start');
      _expectField(FirstRunStep.account, b, s,
          FirstRunIssue.accountNotVerified, 'first_run_account_verify');
      final r = _hq().copyWith(pack: _tablesPack(), tablesCount: 'x');
      _expectField(FirstRunStep.prep, r, s, FirstRunIssue.tablesCountInvalid,
          'first_run_tables_count');
      // اختيار الفرع المزامَن: لا حقلَ ثابتاً.
      final synced = b.copyWith(checks: const FirstRunChecks(firstSyncDone: true));
      expect(validateStep(FirstRunStep.firstSync, synced, s),
          FirstRunIssue.branchNotSelected);
      expect(
          firstRunIssueFieldKey(FirstRunIssue.branchNotSelected, synced, s), isNull);
    });
  });

  group('الصفوف المحسوبة', () {
    const s = FirstRunSecrets();
    test('رمز الفرع الرئيسي أطول من الحدّ ثم صفُّ الفروع', () {
      final d = _hq();
      _expectField(FirstRunStep.company, d.copyWith(branchCode: 'ABCDEFGHIJK'), s,
          FirstRunIssue.branchCodeTooLong, 'first_run_branch_code');
      _expectField(
          FirstRunStep.company,
          d.copyWith(branches: const [
            FirstRunBranchRow(code: 'AMM', name: 'عمّان'),
            FirstRunBranchRow(code: 'ABCDEFGHIJK', name: 'إربد'),
          ]),
          s,
          FirstRunIssue.branchCodeTooLong,
          'first_run_hq_branch_code_1');
    });

    test('صفُّ فرعٍ ناقص: الرمزُ أو الاسم، وأوّلُ صفٍّ ناقص', () {
      final d = _hq();
      _expectField(
          FirstRunStep.company,
          d.copyWith(branches: const [
            FirstRunBranchRow(code: 'AMM', name: 'عمّان'),
            FirstRunBranchRow(code: 'IRB', name: ' '),
          ]),
          s,
          FirstRunIssue.branchRowsIncomplete,
          'first_run_hq_branch_name_1');
      _expectField(
          FirstRunStep.company,
          d.copyWith(branches: const [
            FirstRunBranchRow(code: '', name: 'عمّان'),
            FirstRunBranchRow(code: 'IRB', name: ''),
          ]),
          s,
          FirstRunIssue.branchRowsIncomplete,
          'first_run_hq_branch_code_0');
    });

    test('رمزان مكرّران (بغضّ الحالة): الصفُّ الثاني', () {
      _expectField(
          FirstRunStep.company,
          _hq().copyWith(branches: const [
            FirstRunBranchRow(code: 'AMM', name: 'عمّان'),
            FirstRunBranchRow(code: 'amm', name: 'إربد'),
          ]),
          s,
          FirstRunIssue.branchCodesDuplicate,
          'first_run_hq_branch_code_1');
    });

    FirstRunSecrets pw(Map<int, String> m) => _admin.copyWith(userPasswords: m);

    test('مستخدمٌ ناقص: الاسم ثم اسم الدخول ثم الدور', () {
      final d = _hq();
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1), _u(2, name: '')]),
          pw({1: 'c1c1c1c1', 2: 'c2c2c2c2'}),
          FirstRunIssue.userRowsIncomplete,
          'first_run_hq_user_name_1');
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1, username: ' ')]),
          pw({1: 'c1c1c1c1'}),
          FirstRunIssue.userRowsIncomplete,
          'first_run_hq_user_username_0');
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1, role: null)]),
          pw({1: 'c1c1c1c1'}),
          FirstRunIssue.userRowsIncomplete,
          'first_run_hq_user_role_0');
    });

    test('اسم دخول مكرّر أو admin، ونطاقٌ غير صالح', () {
      final d = _hq();
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1, username: 'cash'), _u(2, username: 'CASH')]),
          pw({1: 'c1c1c1c1', 2: 'c2c2c2c2'}),
          FirstRunIssue.usernamesDuplicate,
          'first_run_hq_user_username_1');
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1, username: 'admin')]),
          pw({1: 'c1c1c1c1'}),
          FirstRunIssue.usernamesDuplicate,
          'first_run_hq_user_username_0');
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1), _u(2, scope: 'NOPE')]),
          pw({1: 'c1c1c1c1', 2: 'c2c2c2c2'}),
          FirstRunIssue.userScopeInvalid,
          'first_run_hq_user_scope_1');
    });

    test('كلمة أولية قصيرة أو ضعيفة أو مكرّرة: صفُّ المستخدم المسؤول', () {
      final d = _hq();
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1), _u(2)]),
          pw({1: 'c1c1c1c1', 2: 'short'}),
          FirstRunIssue.userPasswordShort,
          'first_run_hq_user_password_1');
      // الضعفُ: تساوي اسمَ الدخول (≥ 8 أحرف كي لا تسبقه «القصيرة»).
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1), _u(2, username: 'cashier1')]),
          pw({1: 'c1c1c1c1', 2: 'cashier1'}),
          FirstRunIssue.userPasswordWeak,
          'first_run_hq_user_password_1');
      _expectField(
          FirstRunStep.users,
          d.copyWith(hqUsers: [_u(1), _u(2)]),
          pw({1: 'c1c1c1c1', 2: 'c1c1c1c1'}),
          FirstRunIssue.userPasswordDuplicate,
          'first_run_hq_user_password_1');
    });
  });
}
FirstRunPack _tablesPack() => FirstRunPack.restaurant;
