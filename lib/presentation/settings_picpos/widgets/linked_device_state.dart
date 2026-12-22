import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';

/// The ONE «revoked» state shown on every linked-device row (general list,
/// cashier card, warehouse card): same word, same look.
class LinkedDeviceRevokedBadge extends StatelessWidget {
  const LinkedDeviceRevokedBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          tr('ملغى'),
          style: const TextStyle(
            fontSize: FontScale.compat115,
            fontWeight: FontWeight.w800,
            color: AppColors.error,
          ),
        ),
      );
}

/// The ONE «revoke» action of a linked-device row. [buttonKey] lands on the
/// button itself so tests (and the one-button-per-device guard) can find it.
class LinkedDeviceRevokeButton extends StatelessWidget {
  const LinkedDeviceRevokeButton({
    super.key,
    required this.buttonKey,
    required this.onPressed,
  });

  final Key buttonKey;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
        key: buttonKey,
        onPressed: onPressed,
        style: TextButton.styleFrom(foregroundColor: AppColors.error),
        icon: const Icon(PhosphorIconsBold.linkBreak, size: 15),
        label: Text(tr('إلغاء الربط')),
      );
}
