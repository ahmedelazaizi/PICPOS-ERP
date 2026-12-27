// LOCK-1 — بعد الترقية: كاشيرات بلا صناديق مخصّصة لن يفتحوا وردية. يُنبَّه من
// يملك «إدارة الخزائن» عند الدخول، قبل أن يكتشفها الكاشير أمام الزبون.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/user_cash_drawer_providers.dart';
import 'user_drawers_dialog.dart';

/// أرقامُ من نُبِّه المديرُ إليهم على هذا الجهاز: لا يعود التنبيه إلا لمستخدمٍ جديد.
const String kMissingDrawersNoticeKey = 'missing_drawers_notice_users';

Future<void> showMissingDrawersNotice(BuildContext context, WidgetRef ref) async {
  try {
    final manager = ref.read(authProvider).user?.id;
    if (manager == null) return;
    final db = ref.read(databaseProvider);
    if (!await db.userHasPermission(manager, PermissionCodes.treasuryManage)) {
      return;
    }
    final missing = await ref.read(usersMissingDrawerProvider.future);
    final seen = ((await db.getSettingValue(kMissingDrawersNoticeKey)) ?? '')
        .split(',')
        .toSet();
    if (missing.every((u) => seen.contains('${u.userId}'))) return;
    if (!context.mounted) return;
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('missing_drawers_notice'),
        title: Text(tr('مستخدمون بلا صندوق مخصّص')),
        content: Text(tr(
          'لا يستطيع هؤلاء فتح وردية قبل أن تخصّص لكل منهم صندوقاً: {p0}',
          {'p0': missing.map((u) => u.userName).join('، ')},
        )),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('لاحقاً')),
          ),
          FilledButton(
            key: const Key('missing_drawers_open'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('صناديق المستخدمين')),
          ),
        ],
      ),
    );
    if (open == null) return; // أُغلق بلا قرار: يُعاد في الدخول التالي.
    await db.setSetting(
        kMissingDrawersNoticeKey, missing.map((u) => u.userId).join(','));
    if (!open || !context.mounted) return;
    await showDialog<void>(
        context: context, builder: (_) => const UserDrawersDialog());
  } catch (e) {
    debugPrint('[MissingDrawers] notice failed (non-fatal): $e');
  }
}
