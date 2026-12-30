import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/typography.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/providers/providers.dart';
import '../../../services/db_encryption_actions.dart';
import '../../settings_picpos/widgets/database_encryption_block.dart';
import '../../settings_picpos/widgets/database_encryption_dialogs.dart';

final _encryptionStatusProvider =
    FutureProvider.autoDispose<DbEncryptionStatus?>((ref) async =>
        ref.watch(dbEncryptionSupportedProvider)
            ? ref.read(dbEncryptionActionsProvider).status()
            : null);

/// يعرض لمدير النظام رمزَ الاسترداد الذي لم يُؤكَّد حفظُه، إن وُجد.
Future<void> promptUnsavedRecoveryCode(
    BuildContext context, WidgetRef ref) async {
  if (!ref.read(dbEncryptionSupportedProvider)) return;
  final codes = await ref.read(currentUserPermissionsProvider.future);
  if (!_isAdmin(codes) || !context.mounted) return;
  await confirmPendingRecoveryCode(
      context, ref.read(dbEncryptionActionsProvider));
  if (context.mounted) ref.invalidate(_encryptionStatusProvider);
}

bool _isAdmin(Iterable<String> codes) =>
    codes.contains('system_admin') || codes.contains('*');

/// ع-8: بجانب أزرار النسخ، ما ينقص نسخَ هذا الجهاز لتُستعاد على جهازٍ آخر. لا
/// يظهر حين لا ينقصها شيء.
class RecoveryCodeTile extends ConsumerWidget {
  const RecoveryCodeTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(_encryptionStatusProvider).value;
    if (status == null) return const SizedBox.shrink();
    final legacy = status.state == DbEncryptionState.legacy ||
        status.state == DbEncryptionState.requested;
    if (!status.recoveryCodePending && !legacy) return const SizedBox.shrink();
    final admin =
        _isAdmin(ref.watch(currentUserPermissionsProvider).value ?? const []);
    final String state;
    if (!status.recoveryCodePending) {
      state = tr(
          'النسخ مشفّرة بمفتاح هذا الجهاز ولا تُستعاد إلا عليه. رقِّ التشفير من الإعدادات ← ربط التطبيقات والأجهزة ← تشفير قاعدة البيانات.');
    } else if (admin) {
      state = tr(
          'لم يُحفظ بعد. بدونه لا تُستعاد نسخ هذا الجهاز على جهاز آخر إن تلف.');
    } else {
      state = tr(
          'لم يُحفظ بعد. اطلب من مدير النظام حفظه، فبدونه لا تُستعاد النسخ على جهاز آخر.');
    }
    return ListTile(
      key: const Key('recovery_code_tile'),
      leading: const Icon(PhosphorIconsBold.key, color: AppColors.warning),
      title: Text(tr('رمز الاسترداد'), style: AppTypography.bodyLarge),
      subtitle: Text(state,
          style: AppTypography.bodySmall.copyWith(color: AppColors.warning)),
      trailing: status.recoveryCodePending && admin
          ? OutlinedButton(
              onPressed: () => promptUnsavedRecoveryCode(context, ref),
              child: Text(tr('عرض الرمز')),
            )
          : null,
    );
  }
}
