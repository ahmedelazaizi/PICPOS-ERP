import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/app_error_handler.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../services/cloud_sync/cloud_link_controller.dart';
import '../../picpos_shell/picpos_dialog.dart';

/// Linked devices › admin phones (admin_security_plan §5.1.4): the line under a
/// phone's name — its user, whether THIS desktop trusts its signing key, and
/// the key's fingerprint so a manual pairing can be compared with the phone.
///
/// The user shown is the one from this desktop's own database
/// (`localUserName`); the cloud's raw id is never displayed as if it were a
/// name (review I2).
String adminDeviceKeySubtitle(Map<String, dynamic> device) {
  final status = '${device['keyStatus'] ?? ''}';
  final label = switch (status) {
    'verified' => tr('جهاز موثَّق'),
    'unverified' => tr('غير موثَّق — لا أوامر قبل تأكيد البصمة'),
    'keyMismatch' => tr('مفتاح مختلف عن الموثَّق — مرفوض'),
    'revoked' => tr('ملغى'),
    _ => tr('بلا مفتاح جهاز (إصدار قديم)'),
  };
  final fingerprint = device['keyFingerprint'];
  final name = device['localUserName'];
  return [
    name is String && name.isNotEmpty ? name : tr('مستخدم غير معروف محلياً'),
    label,
    if (fingerprint is String && fingerprint.isNotEmpty) '${tr('البصمة')}: $fingerprint',
  ].join(' · ');
}

/// D03: «بانتظار التوثيق» — the badge of a phone this desktop does not trust yet.
class AdminDevicePendingBadge extends StatelessWidget {
  const AdminDevicePendingBadge({super.key, required this.device});

  final Map<String, dynamic> device;

  static bool isPending(Map<String, dynamic> device) =>
      device['revoked'] != true && device['keyStatus'] == 'unverified';

  @override
  Widget build(BuildContext context) => Container(
    key: Key('ld_admin_pending_${device['deviceId']}'),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.warning.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      tr('بانتظار التوثيق'),
      style: const TextStyle(
        fontSize: FontScale.compat115,
        fontWeight: FontWeight.w800,
        color: AppColors.warning,
      ),
    ),
  );
}

/// «تأكيد البصمة»: shown only for a phone whose key this desktop has not
/// verified (manual pairing). Trusting it is an explicit decision after the
/// fingerprint was compared with the one on the phone; without it the phone
/// cannot send commands. The dialog names the LOCAL user the phone will act
/// as, so the owner confirms who holds the phone, not just a fingerprint.
class AdminDeviceConfirmButton extends StatelessWidget {
  const AdminDeviceConfirmButton({
    super.key,
    required this.controller,
    required this.device,
    this.onDone,
  });

  final CloudLinkController controller;
  final Map<String, dynamic> device;
  final VoidCallback? onDone;

  static bool isNeeded(Map<String, dynamic> device) => device['keyStatus'] == 'unverified';

  Future<void> _run(BuildContext context) async {
    final fingerprint = '${device['keyFingerprint'] ?? ''}';
    final localName = device['localUserName'];
    if (localName is! String || localName.isEmpty) {
      // The cloud names a user this desktop does not know: nothing to confirm.
      AppToast.show(context, tr('هذا المستخدم غير موجود على جهاز المكتب؛ لا يمكن توثيق الهاتف'));
      return;
    }
    final confirmed = await showPicPosConfirm(
      context,
      icon: PhosphorIconsBold.fingerprint,
      title: tr('تأكيد بصمة الهاتف'),
      message: tr(
        'سيعمل هذا الهاتف باسم المستخدم: {user}. تأكد أنه هاتفه فعلاً، وقارن هذه البصمة بالمعروضة في إعدادات تطبيق الإدارة على الهاتف. إن تطابقتا فقط أكّد: {fp}',
        {'user': localName, 'fp': fingerprint},
      ),
      confirmLabel: tr('البصمتان متطابقتان'),
    );
    if (!confirmed || !context.mounted) return;
    try {
      await controller.confirmAdminDeviceFingerprint(
        deviceId: '${device['deviceId']}',
        userGlobalId: '${device['userGlobalId'] ?? ''}',
        publicKey: '${device['devicePublicKey'] ?? ''}',
        fingerprint: fingerprint,
      );
      if (context.mounted) AppToast.show(context, tr('تم توثيق الهاتف'));
      onDone?.call();
    } on StateError catch (error) {
      if (!context.mounted) return;
      if (error.message == 'no_local_pairing_for_user') {
        AppToast.show(context, tr('لم يُصدَر رمز إقران من هذا الجهاز لهذا المستخدم؛ أصدر رمزاً جديداً وأعد الإقران'));
      } else {
        AppErrorHandler.handle(context, error, StackTrace.current);
      }
    } catch (error, stack) {
      if (context.mounted) AppErrorHandler.handle(context, error, stack);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: Key('ld_admin_confirm_${device['deviceId']}'),
    onPressed: () => _run(context),
    icon: const Icon(PhosphorIconsBold.fingerprint, size: 15),
    label: Text(tr('تأكيد البصمة')),
  );
}
