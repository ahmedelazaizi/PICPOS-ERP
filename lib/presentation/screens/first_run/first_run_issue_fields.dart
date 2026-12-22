// خريطةُ «سبب المنع ← الحقل المسؤول»: طبقةُ عرضٍ فوق `FirstRunIssue` دون تغيير
// `first_run_validation.dart`. عند نقر «التالي» والخطوةُ غيرُ صالحة يبقى المعالجُ
// على الخطوة ويُظهر `s.error` عند الحقل (`errorText`) ويُركِّزه.
//
// المفتاحُ هو `ValueKey<String>` الذي تضعه الخطوةُ على `FirstRunField`/الزرّ
// (`first_run_company_name`…). الصفوفُ المتكرّرة (فروعٌ ومستخدمو مقرّ) تُحسب
// بحسب المسودّة؛ وما لا حقلَ له في الواجهة موثَّقٌ في [kFirstRunIssueNoField]
// وتبقى رسالتُه في التذييل (`first_run_error`).
library;

import 'package:flutter/material.dart';

import '../../../domain/models/first_run/first_run_draft.dart';
import '../../../domain/models/first_run/first_run_path.dart';
import '../../../domain/models/first_run/first_run_steps.dart';
import '../../../domain/models/first_run/first_run_validation.dart';
import 'first_run_view_state.dart';

/// أسبابٌ لحقلٍ (أو عنصرٍ) واحدٍ ثابتٍ في الخطوة.
const Map<FirstRunIssue, String> kFirstRunIssueFieldKeys = {
  FirstRunIssue.companyNameRequired: 'first_run_company_name',
  // بطاقتا العملة لا حقلُ نصّ: يُمرَّر إليهما التمريرُ فقط (T3 تضع الخطأ عليهما).
  FirstRunIssue.currencyRequired: 'first_run_currency_JOD',
  FirstRunIssue.fiscalYearInvalid: 'first_run_fiscal_year',
  FirstRunIssue.branchNameRequired: 'first_run_branch_name',
  FirstRunIssue.warehouseRequired: 'first_run_warehouse_name',
  FirstRunIssue.adminPasswordShort: 'first_run_admin_password',
  FirstRunIssue.adminPasswordMismatch: 'first_run_admin_password_confirm',
  FirstRunIssue.developerPasswordShort: 'first_run_dev_password',
  FirstRunIssue.developerPasswordMismatch: 'first_run_dev_password_confirm',
  FirstRunIssue.tablesCountInvalid: 'first_run_tables_count',
  FirstRunIssue.endpointRequired: 'first_run_link_endpoint',
  FirstRunIssue.portInvalid: 'first_run_link_port',
  FirstRunIssue.deviceNameRequired: 'first_run_link_device',
  FirstRunIssue.linkNotVerified: 'first_run_link_connect',
  FirstRunIssue.storageNotChecked: 'first_run_storage_recheck',
  FirstRunIssue.serverNotProvisioned: 'first_run_pg_provision',
  FirstRunIssue.firstSyncPending: 'first_run_sync_start',
  FirstRunIssue.accountNotVerified: 'first_run_account_verify',
  FirstRunIssue.pgHostRequired: 'first_run_pg_host',
  FirstRunIssue.pgPortInvalid: 'first_run_pg_port',
  FirstRunIssue.pgDatabaseRequired: 'first_run_pg_database',
  FirstRunIssue.pgUserRequired: 'first_run_pg_user',
  FirstRunIssue.offlineDaysInvalid: 'first_run_offline_days',
};

/// أسبابٌ يتبع حقلُها صفَّ فرعٍ أو مستخدمٍ فتُحسب بـ[firstRunIssueFieldKey].
const Set<FirstRunIssue> kFirstRunRowIssues = {
  FirstRunIssue.branchCodeTooLong,
  FirstRunIssue.branchRowsIncomplete,
  FirstRunIssue.branchCodesDuplicate,
  FirstRunIssue.userRowsIncomplete,
  FirstRunIssue.usernamesDuplicate,
  FirstRunIssue.userScopeInvalid,
  FirstRunIssue.userPasswordShort,
  FirstRunIssue.userPasswordWeak,
  FirstRunIssue.userPasswordDuplicate,
};

/// أسبابٌ بلا حقلٍ في الواجهة، وسببُ ذلك. تُعرَض في التذييل فقط.
const Map<FirstRunIssue, String> kFirstRunIssueNoField = {
  FirstRunIssue.currencyUnsupported:
      'unreachable from the UI: the two currency chips are fixed (JOD/EGP); '
          'only a hand-edited draft can trigger it',
  FirstRunIssue.branchNotSelected:
      'branch choice is a dynamic list of cards keyed by the synced branch id '
          '(first_run_sync_branch_<id>), not a fixed field',
  FirstRunIssue.mirrorAdminRequired:
      'never raised by validateStep and there is no mirror-admin field in the '
          'UI (the mirror path is hidden)',
};

/// الصفحةُ الفرعيّةُ المالكةُ لكلّ سببٍ (فهرسٌ من 0) داخل خطوته. الخطواتُ ذاتُ
/// الصفحةِ الواحدةِ كلُّ أسبابها 0. الشركة: 0 «المنشأة والفروع/الباقة»،
/// 1 «العملة والضريبة». المستخدمون (المقرّ): 0 «المسؤول وكلمة المطوّر»،
/// 1 «مستخدمو الفروع والأوفلاين». يُقصّ الفهرسُ لعدد صفحات الخطوة الفعليّ.
const Map<FirstRunIssue, int> kFirstRunIssueSubPage = {
  FirstRunIssue.companyNameRequired: 0,
  FirstRunIssue.currencyRequired: 1,
  FirstRunIssue.currencyUnsupported: 1,
  FirstRunIssue.fiscalYearInvalid: 1,
  FirstRunIssue.branchNameRequired: 0,
  FirstRunIssue.warehouseRequired: 0,
  FirstRunIssue.branchCodeTooLong: 0,
  FirstRunIssue.branchRowsIncomplete: 0,
  FirstRunIssue.branchCodesDuplicate: 0,
  FirstRunIssue.adminPasswordShort: 0,
  FirstRunIssue.adminPasswordMismatch: 0,
  FirstRunIssue.developerPasswordShort: 0,
  FirstRunIssue.developerPasswordMismatch: 0,
  FirstRunIssue.userRowsIncomplete: 1,
  FirstRunIssue.usernamesDuplicate: 1,
  FirstRunIssue.userScopeInvalid: 1,
  FirstRunIssue.tablesCountInvalid: 0,
  FirstRunIssue.endpointRequired: 0,
  FirstRunIssue.portInvalid: 0,
  FirstRunIssue.deviceNameRequired: 0,
  FirstRunIssue.linkNotVerified: 0,
  FirstRunIssue.storageNotChecked: 0,
  FirstRunIssue.serverNotProvisioned: 0,
  FirstRunIssue.firstSyncPending: 0,
  FirstRunIssue.accountNotVerified: 0,
  FirstRunIssue.pgHostRequired: 0,
  FirstRunIssue.pgPortInvalid: 0,
  FirstRunIssue.pgDatabaseRequired: 0,
  FirstRunIssue.pgUserRequired: 0,
  FirstRunIssue.userPasswordShort: 1,
  FirstRunIssue.userPasswordWeak: 1,
  FirstRunIssue.userPasswordDuplicate: 1,
  FirstRunIssue.offlineDaysInvalid: 1,
  FirstRunIssue.branchNotSelected: 0,
  FirstRunIssue.mirrorAdminRequired: 0,
};

/// فهرسُ الصفحة الفرعيّة المالكة لـ[issue] في [step] من [path] (مقصوصٌ إلى عدد
/// صفحات الخطوة: المستقلُّ صفحةٌ واحدةٌ للمستخدمين فيرجع 0).
int firstRunIssueSubPage(
  FirstRunIssue issue,
  FirstRunStep step,
  FirstRunPath path,
) {
  final last = firstRunSubPageCount(step, path) - 1;
  final owner = kFirstRunIssueSubPage[issue] ?? 0;
  return owner > last ? last : owner;
}

/// مفتاحُ حقل [issue] الحاليّ في [d]/[s]، أو `null` إن لم يكن له حقل
/// ([kFirstRunIssueNoField]) أو لم يُعثر على الصفّ المسؤول.
String? firstRunIssueFieldKey(
  FirstRunIssue issue,
  FirstRunDraft d,
  FirstRunSecrets s,
) {
  final fixed = kFirstRunIssueFieldKeys[issue];
  if (fixed != null) return fixed;
  if (!kFirstRunRowIssues.contains(issue)) return null;
  switch (issue) {
    case FirstRunIssue.branchCodeTooLong:
      if (d.branchCode.trim().length > kFirstRunBranchCodeMax) {
        return 'first_run_branch_code';
      }
      for (var i = 0; i < d.branches.length; i++) {
        if (d.branches[i].code.trim().length > kFirstRunBranchCodeMax) {
          return 'first_run_hq_branch_code_$i';
        }
      }
      return null;
    case FirstRunIssue.branchRowsIncomplete:
      for (var i = 0; i < d.branches.length; i++) {
        final b = d.branches[i];
        if (b.code.trim().isEmpty) return 'first_run_hq_branch_code_$i';
        if (b.name.trim().isEmpty) return 'first_run_hq_branch_name_$i';
      }
      return null;
    case FirstRunIssue.branchCodesDuplicate:
      final seen = <String>{};
      for (var i = 0; i < d.branches.length; i++) {
        if (!seen.add(d.branches[i].code.trim().toUpperCase())) {
          return 'first_run_hq_branch_code_$i';
        }
      }
      return null;
    default:
      return _userRowKey(issue, d, s);
  }
}

/// يُعيد تمرير حلقة `_users` في التحقّق ليجد أوّل مستخدمٍ فشل بـ[issue].
String? _userRowKey(FirstRunIssue issue, FirstRunDraft d, FirstRunSecrets s) {
  if (d.path != FirstRunPath.hq) return null;
  final names = <String>{kFirstRunAdminUsername};
  final passwords = <String>{s.adminPassword};
  final scopes = <String>{
    'HQ',
    'ALL',
    for (final b in d.branches) b.code.trim().toUpperCase(),
  };
  for (var i = 0; i < d.hqUsers.length; i++) {
    final u = d.hqUsers[i];
    if (u.name.trim().isEmpty || u.username.trim().isEmpty || u.roleId == null) {
      if (issue != FirstRunIssue.userRowsIncomplete) return null;
      if (u.name.trim().isEmpty) return 'first_run_hq_user_name_$i';
      if (u.username.trim().isEmpty) return 'first_run_hq_user_username_$i';
      return 'first_run_hq_user_role_$i';
    }
    if (!names.add(u.username.trim().toLowerCase())) {
      return issue == FirstRunIssue.usernamesDuplicate
          ? 'first_run_hq_user_username_$i'
          : null;
    }
    if (!scopes.contains(u.scope.trim().toUpperCase())) {
      return issue == FirstRunIssue.userScopeInvalid
          ? 'first_run_hq_user_scope_$i'
          : null;
    }
    final pw = s.userPasswords[u.rowId] ?? '';
    final lower = pw.toLowerCase();
    final String? passwordIssue = pw.length < kFirstRunPasswordMin
        ? 'short'
        : (lower == kFirstRunAdminUsername ||
                lower == u.username.trim().toLowerCase())
            ? 'weak'
            : !passwords.add(pw)
                ? 'dup'
                : null;
    if (passwordIssue != null) {
      final matches = switch (issue) {
        FirstRunIssue.userPasswordShort => passwordIssue == 'short',
        FirstRunIssue.userPasswordWeak => passwordIssue == 'weak',
        FirstRunIssue.userPasswordDuplicate => passwordIssue == 'dup',
        _ => false,
      };
      return matches ? 'first_run_hq_user_password_$i' : null;
    }
  }
  return null;
}

/// يمرّر رسالةَ خطأ الحقل المسؤول إلى `FirstRunField` دون أن تعدّل الخطواتُ
/// نفسَها: الحقلُ يقرأها بمفتاحه إن لم يُمرَّر له `errorText` صريح.
class FirstRunFieldErrorScope extends InheritedWidget {
  const FirstRunFieldErrorScope({
    super.key,
    required this.fieldKey,
    required this.message,
    required super.child,
  });

  /// مفتاحُ الحقل المسؤول (`null` ⇒ لا خطأ على حقل).
  final String? fieldKey;
  final String? message;

  /// رسالةُ الخطأ لحقلٍ مفتاحُه [key]، أو `null`.
  static String? messageFor(BuildContext context, Key? key) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<FirstRunFieldErrorScope>();
    if (scope == null || scope.fieldKey == null || key is! ValueKey<String>) {
      return null;
    }
    return key.value == scope.fieldKey ? scope.message : null;
  }

  @override
  bool updateShouldNotify(FirstRunFieldErrorScope old) =>
      old.fieldKey != fieldKey || old.message != message;
}

/// يمرّر إلى العنصر ذي المفتاح [fieldKey] تحت [root] ويُركّز حقلَ النصّ فيه إن وُجد.
/// يُستدعى بعد رسم الإطار الذي يحوي الخطأ. يُرجع `true` إن وُجد العنصر.
bool focusFirstRunField(BuildContext root, String fieldKey) {
  Element? found;
  void find(Element e) {
    if (found != null) return;
    if (e.widget.key == ValueKey<String>(fieldKey)) {
      found = e;
      return;
    }
    e.visitChildren(find);
  }

  root.visitChildElements(find);
  final target = found;
  if (target == null) return false;
  Scrollable.ensureVisible(target, alignment: 0.15);
  FocusNode? node;
  void findEditable(Element e) {
    if (node != null) return;
    final w = e.widget;
    if (w is EditableText) {
      node = w.focusNode;
      return;
    }
    e.visitChildren(findEditable);
  }

  target.visitChildren(findEditable);
  node?.requestFocus();
  return true;
}
