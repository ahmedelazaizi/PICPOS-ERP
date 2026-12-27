/// User-facing error messages for the PicPos cashier.
///
/// Maps machine error codes (including `permission_denied:<perm>` and the
/// server's `User #5 lacks permission: <perm>` wording) to localized text.
/// A raw code never reaches the screen in a release build; only for codes
/// this app cannot translate does a debug build append the original detail.
///
/// This file is also the ONE place that names permissions in human words
/// ([permissionLabel]); the manager-approval dialog uses it too.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'strings.dart';
import 'package:picpos_permissions/picpos_permissions.dart';
import '../sales/pos_approval_gate.dart' show permissionFromErrorCode;

export '../sales/pos_approval_gate.dart' show permissionFromErrorCode;

/// Permission code → (Arabic label, English label).
const _permissionLabels = <String, (String, String)>{
  Perm.posPaymentCredit: ('البيع الآجل (يلزم اعتماد مدير)', 'Credit sale (requires manager approval)'),
  Perm.posPaymentCard: ('الدفع بالبطاقة', 'Card payment'),
  Perm.posPaymentTransfer: ('التحويل البنكي', 'Bank transfer'),
  Perm.posPaymentMultiple: ('الدفع المختلط', 'Mixed payment'),
  Perm.salesReturnCreate: ('إنشاء مرتجع مبيعات', 'Create sales return'),
  Perm.posPriceEdit: ('تعديل السعر', 'Price edit'),
  Perm.voidPaidInvoice: ('إلغاء فاتورة مدفوعة', 'Void paid invoice'),
  Perm.tablesView: ('عرض الطاولات', 'View tables'),
  Perm.tablesPosAccess: ('فتح الطاولات', 'Open tables'),
  Perm.tablesAddItems: ('إضافة أصناف للطاولة', 'Add table items'),
  Perm.tablesPrintBill: ('طلب فاتورة الطاولة', 'Request the table bill'),
  Perm.kitchenManage: ('إدارة المطبخ', 'Manage the kitchen'),
};

/// Error code → existing string key, for codes whose key is not `err_<code>`.
const _codeAliases = <String, String>{
  'totals_mismatch': 'totalsMismatch',
  'http_500': 'err_internal_error',
};

/// Whether unmapped codes append their raw detail (debug builds only).
/// Tests switch it off to prove the release behaviour.
bool userFacingErrorShowsDetail = kDebugMode;

/// Human name of permission [perm]; null when this app has no label for it.
String? permissionLabel(BuildContext context, String perm) {
  final label = _permissionLabels[perm];
  if (label == null) return null;
  return S.of(context).isAr ? label.$1 : label.$2;
}

/// A user-facing message for an API error [code].
///
/// [rawDetail] (the server's message) is only shown, in debug builds, for
/// codes without a translation.
String userFacingError(BuildContext context, String code, {String? rawDetail}) {
  final t = S.of(context);
  final lower = code.toLowerCase();

  final perm = permissionFromErrorCode(code);
  if (perm != null) {
    final label = permissionLabel(context, perm);
    if (label != null) {
      return t.isAr ? 'ليس لديك صلاحية: $label' : 'You do not have permission: $label';
    }
    return _unmapped(t('err_permission_denied'), rawDetail ?? code);
  }

  final alias = _codeAliases[lower];
  if (alias != null) return t(alias);
  if (S.hasError(lower)) return t('err_$lower');

  return _unmapped(t('err_rejected'), rawDetail ?? code);
}

String _unmapped(String message, String detail) =>
    userFacingErrorShowsDetail ? '$message\n$detail' : message;
