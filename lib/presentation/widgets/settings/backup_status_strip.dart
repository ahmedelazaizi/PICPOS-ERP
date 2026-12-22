import 'package:flutter/material.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/theme/app_colors.dart';

/// شريط حالة النسخ الاحتياطي (سياسة الاحتفاظ الهجينة): آخر نسخة ناجحة، عدد النسخ المحمية
/// (قبل الترحيل/التصفير)، وتحذير المساحة عند فشل آخر نسخة بسببها. يقرأ خريطة
/// `getBackupStats` فقط — لا يستورد طبقة البيانات. نصوصه داخل `build` (لا `final` مهيّأ).
class BackupStatusStrip extends StatelessWidget {
  const BackupStatusStrip({super.key, required this.stats});

  final Map<String, dynamic> stats;

  static String _mb(num bytes) => (bytes / (1024 * 1024)).toStringAsFixed(0);

  @override
  Widget build(BuildContext context) {
    final lastBackup = stats['lastBackup'] as DateTime?;
    final protectedCount = (stats['protectedCount'] as int?) ?? 0;
    final warning = stats['spaceWarning'] as Map?;
    final lastText = lastBackup == null
        ? tr('لا توجد نسخة ناجحة بعد')
        : tr('آخر نسخة ناجحة: {p0}', {
            'p0': '${lastBackup.year}-${lastBackup.month.toString().padLeft(2, '0')}-'
                '${lastBackup.day.toString().padLeft(2, '0')} '
                '${lastBackup.hour.toString().padLeft(2, '0')}:'
                '${lastBackup.minute.toString().padLeft(2, '0')}',
          });

    String? warningText;
    if (warning != null) {
      final required = warning['requiredBytes'] as int? ?? 0;
      final free = warning['freeBytes'] as int?;
      warningText = free == null
          ? tr('تعذّر أخذ النسخة الاحتياطية: امتلأ القرص أثناء الكتابة. حرّر مساحة ثم أعد المحاولة.')
          : tr('تعذّر أخذ النسخة الاحتياطية: المساحة الحرة {p0} MB والمطلوب {p1} MB. حرّر مساحة ثم أعد المحاولة.',
              {'p0': _mb(free), 'p1': _mb(required)});
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (warningText != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.error.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: AppColors.error.withValues(alpha: 0.4)),
            ),
            child: Text(
              warningText,
              style: const TextStyle(color: AppColors.error, fontSize: FontScale.caption, fontWeight: FontWeight.bold),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            protectedCount > 0
                ? '$lastText  •  ${tr('نسخ محمية (قبل الترحيل/التصفير): {p0}', {'p0': protectedCount})}'
                : lastText,
            style: TextStyle(fontSize: FontScale.caption, color: Colors.grey[600]),
          ),
        ),
      ],
    );
  }
}
