import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../data/providers/providers.dart';
import '../../services/manager_approval_cache.dart';
import 'permission_guard.dart';

/// يطلب الموافقةَ لمن منحتُه `customer_refund` مشروطة، قبل كلّ سند صرفٍ لعميل.
///
/// غيرُ المشروط يمضي، ومن لا يملكها يرفضه موضعُ الكتابة
/// (`requireCustomerRefundAuthority`). ولا يستعمل `ensurePermission`: ذاكرتُها
/// تُمرِّر سنداً ثانياً خلال دقيقةٍ بموافقة الأول، ثم ترفضه الخدمة.
Future<bool> ensureCustomerRefundApproval(
    WidgetRef ref, BuildContext context) async {
  const code = PermissionCodes.customerRefund;
  final perms =
      ref.read(currentUserPermissionsProvider).value ?? const <String>[];
  if (!PermissionCodes.isConditionalIn(perms, code)) return true;
  final approved = await requestManagerApproval(context,
      actionName: tr('سند صرف للعميل'), permission: code);
  ManagerApprovalCache.instance.consume(code);
  return approved;
}
