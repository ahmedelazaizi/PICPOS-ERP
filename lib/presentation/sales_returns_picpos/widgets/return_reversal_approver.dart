// المعتمِد في حوار «عكس مرتجع مرحَّل»: مسؤولٌ **آخرُ** غيرُ المنفِّذ يملك
// `approve_journal` يُدخل كلمةَ مروره (نمطُ `ManagerApprovalDialog` القائم نفسُه
// بلا ابتكار). يُعاد معرّفُه ليُحفظ في القيد والسجلّ الرقابيّ؛ و`null` إن أُلغيت
// الموافقةُ أو لم يُعرَف المعتمِد.
//
// مزوِّدٌ لا دالّةٌ ثابتة كي يستبدله الاختبارُ دون فتح حوار كلمة المرور.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../widgets/manager_approval_dialog.dart';

typedef ReturnReversalApprover = Future<int?> Function(BuildContext context);

final returnReversalApproverProvider =
    Provider<ReturnReversalApprover>((ref) => _askReturnReversalApprover);

Future<int?> _askReturnReversalApprover(BuildContext context) async {
  int? approver;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ManagerApprovalDialog(
      permission: PermissionCodes.accountingJournalApprove,
      actionName: tr('عكس مرتجع مبيعات مرحَّل'),
      scope: 'sales_return_reversal',
      onApproved: (d) => approver = d.approverId,
    ),
  );
  final id = approver;
  return ok == true && id != null && id > 0 ? id : null;
}
