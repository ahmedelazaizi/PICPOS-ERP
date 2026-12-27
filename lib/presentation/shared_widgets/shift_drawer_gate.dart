// LOCK-1 — قبل سؤال الكاشير عن الرصيد الافتتاحي: هل له صندوق يفتح به وردية؟
//
// الإنفاذُ في `AppDatabase.openShift`؛ هذا الملف يقول السبب قبل السؤال بدل رفضٍ
// بعده، ويعطي المدير الواقف بجانب الكاشير مخرجاً من المكان نفسه.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/database/sync_interceptor.dart';
import '../../data/providers/providers.dart';
import '../../data/providers/user_cash_drawer_providers.dart';
import '../../services/manager_approval_cache.dart';
import '../../services/manager_approval_ledger.dart';
import '../picpos_shell/picpos_dialog.dart';
import '../widgets/manager_approval_dialog.dart';

/// `true` = يمضي فتحُ الوردية. و`false` = لا صندوقَ للمستخدم وقد عُرض السبب.
///
/// [automatic]: السؤالُ من الدخول لا من ضغطة المستخدم؛ فمن لا يملك صلاحية فتح
/// وردية أصلاً (محاسب، مخزني) لا يُزعَج برسالةٍ لا تخصّه.
Future<bool> ensureShiftDrawer(
  BuildContext context,
  WidgetRef ref,
  int userId, {
  bool automatic = false,
}) async {
  try {
    try {
      await ref.read(shiftDrawerCheckProvider)(userId);
      return true;
    } on CashDrawerException {
      if (automatic &&
          !await ref
              .read(databaseProvider)
              .userHasPermission(userId, PermissionCodes.posShiftOpen)) {
        return false;
      }
    }
  } catch (e) {
    // تعذّرُ السؤال ليس رفضاً: الفتحُ نفسُه يحسم ويُظهر خطأه.
    debugPrint('[ShiftDrawerGate] check failed: $e');
    return true;
  }
  if (!context.mounted) return false;
  final created = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ShiftDrawerMissingDialog(userId: userId),
  );
  return created == true;
}

/// «لا يوجد صندوق مخصّص لك» — ومعها إنشاءُ الصندوق بموافقة المدير.
///
/// على جهاز عميل لا زرّ: الصندوقُ يُنشأ على الرئيسي بجلسة المدير نفسه، والموافقةُ
/// لا ترفع كاشيراً إلى صلاحيةٍ ليست له.
class ShiftDrawerMissingDialog extends ConsumerStatefulWidget {
  const ShiftDrawerMissingDialog({super.key, required this.userId});

  final int userId;

  @override
  ConsumerState<ShiftDrawerMissingDialog> createState() =>
      _ShiftDrawerMissingDialogState();
}

class _ShiftDrawerMissingDialogState
    extends ConsumerState<ShiftDrawerMissingDialog> {
  static const _scope = 'user_drawer';
  bool _busy = false;
  String? _error;

  Future<void> _createWithManager() async {
    int? managerId;
    final approved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManagerApprovalDialog(
        permission: PermissionCodes.treasuryManage,
        actionName: tr('إنشاء صندوق للكاشير'),
        scope: _scope,
        onApproved: (decision) => managerId = decision.approverId,
      ),
    );
    if (approved != true || !mounted) return;
    // موافقةٌ على هذا الصندوق وحده: لا تبقى إذناً بإدارة الخزائن للكاشير.
    ManagerApprovalCache.instance
        .consume(PermissionCodes.treasuryManage, scope: _scope);
    final requesterId = ref.read(authProvider).user?.id;
    if (requesterId != null) {
      ManagerApprovalLedger.instance
          .revoke(PermissionCodes.treasuryManage, requesterId: requesterId);
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(databaseProvider)
          .createUserCashDrawer(userId: widget.userId, actorUserId: managerId);
      ref.invalidate(allSafesProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final onClient = SyncInterceptor.isClientMode;
    return PicPosDialog(
      icon: PhosphorIconsBold.wallet,
      accent: AppColors.warning,
      width: 480,
      title: tr('لا يمكن فتح الوردية'),
      body: [
        PicPosDialogBanner(
          key: const Key('shift_drawer_missing'),
          icon: PhosphorIconsBold.warning,
          color: AppColors.warning,
          text: tr(kShiftDrawerMissingMessage),
        ),
        if (onClient) ...[
          const SizedBox(height: 10),
          Text(tr('يخصّصه المدير من الجهاز الرئيسي أو بدخوله من أي جهاز، ثم أعد فتح الوردية.')),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          PicPosDialogBanner(
            icon: PhosphorIconsBold.warningCircle,
            color: AppColors.error,
            text: _error!,
          ),
        ],
      ],
      cancelLabel: tr('إغلاق'),
      onCancel: () {
        if (!_busy) Navigator.of(context).pop(false);
      },
      primaryAction: onClient
          ? null
          : PicPosDialogAction(
              label: tr('إنشاء الصندوق الآن بموافقة المدير'),
              icon: PhosphorIconsBold.userCheck,
              busy: _busy,
              onPressed: _busy ? null : _createWithManager,
            ),
    );
  }
}
