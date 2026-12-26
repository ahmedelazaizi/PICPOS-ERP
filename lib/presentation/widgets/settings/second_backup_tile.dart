import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/design_system/typography.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../data/providers/second_backup_provider.dart';

/// BLK-1 (م-6): وجهةٌ ثانية لكلّ نسخةٍ احتياطية، على قرصٍ آخر.
class SecondBackupTile extends ConsumerWidget {
  const SecondBackupTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folder = ref.watch(secondBackupProvider).value;
    if (folder == null || !folder.supported) return const SizedBox.shrink();
    final path = folder.path;
    final String state;
    if (path == null) {
      state = tr('لم تُختَر. النسخ كلها على قرص القاعدة، وتضيع معه إن تلف.');
    } else if (folder.sameDisk) {
      state = tr('{p0} — على قرص القاعدة نفسه: اختر قرصاً آخر.', {'p0': path});
    } else {
      state = path;
    }
    final warn = path == null || folder.sameDisk;
    return ListTile(
      leading: const Icon(PhosphorIconsBold.hardDrives, color: AppColors.info),
      title: Text(tr('نسخة ثانية على قرص آخر'), style: AppTypography.bodyLarge),
      subtitle: Text(
        state,
        style: warn
            ? AppTypography.bodySmall.copyWith(color: AppColors.warning)
            : AppTypography.bodySmall,
      ),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (path != null)
          IconButton(
            tooltip: tr('إلغاء الوجهة الثانية'),
            icon: const Icon(PhosphorIconsBold.x, size: IconScale.small),
            onPressed: () => ref.read(secondBackupProvider.notifier).clear(),
          ),
        OutlinedButton(
          onPressed: () => _choose(context, ref),
          child: Text(tr('اختيار المجلد')),
        ),
      ]),
    );
  }

  Future<void> _choose(BuildContext context, WidgetRef ref) async {
    final path = await FilePicker.getDirectoryPath(
        dialogTitle: tr('اختر مجلداً على قرص آخر للنسخ الاحتياطية'));
    if (path == null) return;
    final ok = await ref.read(secondBackupProvider.notifier).choose(path);
    if (!context.mounted) return;
    AppToast.show(
      context,
      ok
          ? tr('ستُحفظ كل نسخة احتياطية هنا أيضاً: {p0}', {'p0': path})
          : tr('تعذّرت الكتابة في المجلد المختار: {p0}', {'p0': path}),
      type: ok ? ToastType.success : ToastType.error,
    );
  }
}
