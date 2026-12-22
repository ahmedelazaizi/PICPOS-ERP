// تحقّق الصفحات الفرعيّة وخريطة «سبب المنع ← (حقل، صفحة فرعيّة)» (WIZ-3):
// `validateSubPage` طبقةُ عرضٍ فوق `validateStep` على نسخةٍ من المسودّة، وكلُّ
// `FirstRunIssue` له صفحةٌ مالكةٌ في خريطة الصفحات ومالكٌ في خريطة الحقول.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_draft.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_path.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_steps.dart';
import 'package:picpos_erp/domain/models/first_run/first_run_validation.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_issue_fields.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_subchecks.dart';
import 'package:picpos_erp/presentation/screens/first_run/first_run_view_state.dart';

FirstRunDraft _d(FirstRunPath path) => FirstRunDraft(draftId: 'x', path: path)
    .copyWith(
      companyName: 'شركة',
      currency: 'JOD',
      branchName: 'الرئيسي',
      warehouseName: 'المخزن',
      branches: const [FirstRunBranchRow(code: 'AMM', name: 'عمّان')],
    );

const _ok = FirstRunSecrets(
  adminPassword: 'S3cretPass',
  adminPasswordConfirm: 'S3cretPass',
  developerPassword: 'dev1',
  developerPasswordConfirm: 'dev1',
);

void main() {
  group('عناوين الصفحات وعددها', () {
    test('الشركة صفحتان للمستقلّ والمقرّ فقط', () {
      expect(firstRunSubPageTitles(FirstRunStep.company, FirstRunPath.standalone),
          ['المنشأة والباقة', 'العملة والضريبة']);
      expect(firstRunSubPageTitles(FirstRunStep.company, FirstRunPath.hq),
          ['المنشأة والفروع', 'العملة والضريبة']);
      expect(firstRunSubPageCount(FirstRunStep.company, FirstRunPath.branch), 1);
    });

    test('المستخدمون صفحتان للمقرّ وصفحةٌ للمستقلّ', () {
      expect(firstRunSubPageTitles(FirstRunStep.users, FirstRunPath.hq),
          ['المسؤول وكلمة المطوّر', 'مستخدمو الفروع والأوفلاين']);
      expect(firstRunSubPageCount(FirstRunStep.users, FirstRunPath.standalone), 1);
      expect(firstRunSubPageTitles(FirstRunStep.users, FirstRunPath.standalone),
          isEmpty);
    });

    test('بقيّة الخطوات صفحةٌ واحدة في كلّ مسار', () {
      for (final p in FirstRunPath.values) {
        for (final st in stepsFor(p)) {
          if (st == FirstRunStep.company || st == FirstRunStep.users) continue;
          expect(firstRunSubPageCount(st, p), 1, reason: '$st/$p');
        }
      }
    });
  });

  group('validateSubPage', () {
    test('الشركة: الصفحة الأولى تفترض العملة والسنة صحيحتين', () {
      final d = _d(FirstRunPath.standalone).copyWith(currency: '', fiscalYear: 0);
      expect(validateStep(FirstRunStep.company, d, _ok),
          FirstRunIssue.currencyRequired);
      expect(
          validateSubPage(FirstRunStep.company, d.path, 0, d, _ok), isNull,
          reason: 'العملة تخصّ الصفحة الثانية');
      expect(validateSubPage(FirstRunStep.company, d.path, 1, d, _ok),
          FirstRunIssue.currencyRequired);
    });

    test('الشركة: الصفحة الأولى تُظهر مشاكلها هي', () {
      final d = _d(FirstRunPath.standalone).copyWith(companyName: ' ');
      expect(validateSubPage(FirstRunStep.company, d.path, 0, d, _ok),
          FirstRunIssue.companyNameRequired);
      expect(
          validateSubPage(FirstRunStep.company, d.path,
              0, d.copyWith(branchName: ''), _ok),
          FirstRunIssue.companyNameRequired);
      final w = _d(FirstRunPath.standalone).copyWith(warehouseName: '');
      expect(validateSubPage(FirstRunStep.company, w.path, 0, w, _ok),
          FirstRunIssue.warehouseRequired);
    });

    test('المقرّ: جدول الفروع في الصفحة الأولى', () {
      final d = _d(FirstRunPath.hq).copyWith(
          branches: const [FirstRunBranchRow(code: 'A', name: '')]);
      expect(validateSubPage(FirstRunStep.company, d.path, 0, d, _ok),
          FirstRunIssue.branchRowsIncomplete);
    });

    test('الشركة: الصفحة الأخيرة = validateStep الكامل ولا تعدّل المسودة', () {
      final d = _d(FirstRunPath.standalone).copyWith(fiscalYear: 1999);
      expect(validateSubPage(FirstRunStep.company, d.path, 1, d, _ok),
          validateStep(FirstRunStep.company, d, _ok));
      expect(validateSubPage(FirstRunStep.company, d.path, 0, d, _ok), isNull);
      expect(d.fiscalYear, 1999, reason: 'النسخة لا المسودّة الأصليّة');
    });

    test('المقرّ/المستخدمون: الأولى للمسؤول والمطوّر، الثانية كاملة', () {
      final hq = _d(FirstRunPath.hq).copyWith(offlineDays: 5, hqUsers: const [
        FirstRunUserRow(name: '', username: '', rowId: 1),
      ]);
      expect(validateSubPage(FirstRunStep.users, hq.path, 0, hq, _ok), isNull);
      expect(validateSubPage(FirstRunStep.users, hq.path, 1, hq, _ok),
          FirstRunIssue.offlineDaysInvalid);
      final short = _ok.copyWith(
          adminPassword: 'abc', adminPasswordConfirm: 'abc');
      expect(validateSubPage(FirstRunStep.users, hq.path, 0, hq, short),
          FirstRunIssue.adminPasswordShort);
      final dev = _ok.copyWith(developerPasswordConfirm: 'zzzz');
      expect(validateSubPage(FirstRunStep.users, hq.path, 0, hq, dev),
          FirstRunIssue.developerPasswordMismatch);
    });

    test('المستقلّ/المستخدمون وبقيّة الخطوات: صفحةٌ واحدةٌ = validateStep', () {
      final d = _d(FirstRunPath.standalone);
      for (final st in stepsFor(d.path)) {
        expect(validateSubPage(st, d.path, 0, d, const FirstRunSecrets()),
            validateStep(st, d, const FirstRunSecrets()),
            reason: '$st');
      }
    });
  });

  group('خريطة issue ← صفحة فرعيّة', () {
    test('كلّ FirstRunIssue له مالكٌ في خريطة الصفحات', () {
      for (final i in FirstRunIssue.values) {
        expect(kFirstRunIssueSubPage.containsKey(i), isTrue, reason: '$i');
        expect(kFirstRunIssueSubPage[i], inInclusiveRange(0, 1), reason: '$i');
      }
      expect(kFirstRunIssueSubPage.keys.toSet(), FirstRunIssue.values.toSet());
    });

    test('ولكلّ issue حقلٌ مالكٌ (ثابتٌ/صفٌّ) أو سببٌ موثَّقٌ لعدم الحقل', () {
      for (final i in FirstRunIssue.values) {
        final owned = kFirstRunIssueFieldKeys.containsKey(i) ||
            kFirstRunRowIssues.contains(i) ||
            kFirstRunIssueNoField.containsKey(i);
        expect(owned, isTrue, reason: '$i');
      }
    });

    test('الصفحةُ المالكةُ تُطابق ما تُظهره validateSubPage', () {
      // مشكلةُ صفحةٍ أولى تظهر بـvalidateSubPage(…, 0) وصفحتُها 0، والعكس.
      void check(FirstRunStep st, FirstRunDraft d, FirstRunSecrets s) {
        final issue = validateStep(st, d, s)!;
        final owner = firstRunIssueSubPage(issue, st, d.path);
        expect(validateSubPage(st, d.path, owner, d, s), isNotNull,
            reason: '$issue يجب أن يظهر في صفحته $owner');
        if (owner > 0) {
          expect(validateSubPage(st, d.path, owner - 1, d, s), isNull,
              reason: '$issue لا يظهر قبل صفحته');
        }
      }

      final sa = _d(FirstRunPath.standalone);
      check(FirstRunStep.company, sa.copyWith(companyName: ''), _ok);
      check(FirstRunStep.company, sa.copyWith(currency: ''), _ok);
      check(FirstRunStep.company, sa.copyWith(currency: 'USD'), _ok);
      check(FirstRunStep.company, sa.copyWith(fiscalYear: 1999), _ok);
      check(FirstRunStep.company, sa.copyWith(branchName: ''), _ok);
      check(FirstRunStep.company, sa.copyWith(warehouseName: ''), _ok);
      check(FirstRunStep.company, sa.copyWith(branchCode: 'ABCDEFGHIJKL'), _ok);
      final hq = _d(FirstRunPath.hq);
      check(FirstRunStep.company, hq.copyWith(branches: const [
        FirstRunBranchRow(code: '', name: 'x')
      ]), _ok);
      check(FirstRunStep.company, hq.copyWith(branches: const [
        FirstRunBranchRow(code: 'A', name: 'x'),
        FirstRunBranchRow(code: 'a', name: 'y'),
      ]), _ok);
      check(FirstRunStep.users, hq,
          _ok.copyWith(adminPassword: 'abc', adminPasswordConfirm: 'abc'));
      check(FirstRunStep.users, hq, _ok.copyWith(adminPasswordConfirm: 'x'));
      check(FirstRunStep.users, hq,
          _ok.copyWith(developerPassword: 'a', developerPasswordConfirm: 'a'));
      check(FirstRunStep.users, hq,
          _ok.copyWith(developerPasswordConfirm: 'zzzz'));
      check(FirstRunStep.users, hq.copyWith(offlineDays: 5), _ok);
      const row = FirstRunUserRow(name: 'س', username: 'u1', roleId: 2, rowId: 1);
      check(FirstRunStep.users,
          hq.copyWith(hqUsers: const [FirstRunUserRow(name: '', username: 'u', rowId: 1)]),
          _ok);
      check(FirstRunStep.users,
          hq.copyWith(hqUsers: [row.copyWith(scope: 'ZZZ')]), _ok);
      check(FirstRunStep.users, hq.copyWith(hqUsers: [row.copyWith(scope: 'AMM')]),
          _ok);
    });

    test('المستقلّ: أسباب المستخدمين تُقصّ إلى الصفحة 0', () {
      expect(
          firstRunIssueSubPage(FirstRunIssue.adminPasswordShort,
              FirstRunStep.users, FirstRunPath.standalone),
          0);
      expect(
          firstRunIssueSubPage(FirstRunIssue.offlineDaysInvalid,
              FirstRunStep.users, FirstRunPath.hq),
          1);
      expect(
          firstRunIssueSubPage(FirstRunIssue.currencyRequired,
              FirstRunStep.company, FirstRunPath.standalone),
          1);
    });
  });
}
