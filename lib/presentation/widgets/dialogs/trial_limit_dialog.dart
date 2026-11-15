import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/trial/trial_limits.dart';
import '../settings/activation_dialog.dart';

/// If [error] is a [TrialLimitException], shows the «نسخة تجريبية: بلغتَ حدّ N …
/// فعّل النظام» dialog (with an activate button) and returns `true` so the
/// caller can skip its generic error toast. Otherwise returns `false`.
Future<bool> showTrialLimitDialogIfNeeded(
  BuildContext context,
  Object error,
) async {
  if (error is! TrialLimitException) return false;
  if (!context.mounted) return true;
  final activate = await showDialog<bool>(
    context: context,
    builder: (ctx) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        key: const ValueKey('trial_limit_dialog'),
        title: Text(tr('نسخة تجريبية')),
        content: Text(error.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('إغلاق')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('تفعيل النظام')),
          ),
        ],
      ),
    ),
  );
  if (activate == true && context.mounted) showActivationDialog(context);
  return true;
}
