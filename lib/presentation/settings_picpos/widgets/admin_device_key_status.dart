import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/utils/app_error_handler.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../services/cloud_sync/cloud_link_controller.dart';
import '../../picpos_shell/picpos_dialog.dart';

/// Linked devices › admin phones (admin_security_plan §5.1.4): the line under a
/// phone's name — its user, whether THIS desktop trusts its signing key, and
/// the key's fingerprint so a manual pairing can be compared with the phone.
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
  return [
    '${device['userGlobalId'] ?? ''}',
    label,
    if (fingerprint is String && fingerprint.isNotEmpty) '${tr('البصمة')}: $fingerprint',
  ].join(' · ');
}

/// «تأكيد البصمة»: shown only for a phone whose key this desktop has not
/// verified (manual pairing). Trusting it is an explicit decision after the
/// fingerprint was compared with the one on the phone; without it the phone
/// cannot send commands.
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
    final confirmed = await showPicPosConfirm(
      context,
      icon: PhosphorIconsBold.fingerprint,
      title: tr('تأكيد بصمة الهاتف'),
      message: tr(
        'قارن هذه البصمة بالمعروضة في إعدادات تطبيق الإدارة على الهاتف. إن تطابقتا فقط أكّد: {fp}',
        {'fp': fingerprint},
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
