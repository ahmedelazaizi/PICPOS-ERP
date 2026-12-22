import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../data/providers/providers.dart';
import 'screens/user_branch_permissions_screen.dart';

/// قيمة بند «الفروع والصلاحيات» في قائمة المستخدم.
const String kUserBranchPermissionsMenuValue = 'branch_permissions';

/// بند قائمة المستخدم «الفروع والصلاحيات»؛ `null` (لا يظهر) لمن لا يملك
/// `user_permissions_manage` (والخادم هو الحكَم أصلاً).
PopupMenuEntry<String>? userBranchPermissionsMenuItem(WidgetRef ref) {
  if (!ref.watch(canManageUserPermissionsProvider)) return null;
  return PopupMenuItem<String>(
    key: const Key('user-branch-permissions-item'),
    value: kUserBranchPermissionsMenuValue,
    child: Text(tr('الفروع والصلاحيات'), style: const TextStyle(fontSize: FontScale.caption)),
  );
}

/// يفتح شاشة الصلاحيات الفردية للمستخدم.
Future<void> openUserBranchPermissions(
  BuildContext context, {
  required int userId,
  required String userName,
}) {
  return Navigator.of(context).push<void>(MaterialPageRoute(
    builder: (_) =>
        UserBranchPermissionsScreen(userId: userId, userName: userName),
  ));
}
