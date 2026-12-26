import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/tr.dart';
import '../../data/providers/backup_failure_provider.dart';

/// BLK-1 (م-6): نسخةٌ احتياطية فشلت تُقال على الشاشة لا في السجلّ وحدَه. يبقى الشريطُ
/// حتى تنجح نسخة، أو يخفيه المستخدم إلى الفشل التالي.
class BackupAlertBanner extends ConsumerWidget {
  const BackupAlertBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alert = ref.watch(backupAlertProvider);
    return ValueListenableBuilder<BackupAlert?>(
      valueListenable: alert,
      builder: (context, a, _) {
        if (a == null) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        final text = switch (a.kind) {
          BackupAlertKind.backup => tr(
              'لم تُؤخذ النسخة الاحتياطية: {p0}. تُعاد المحاولة تلقائياً.',
              {'p0': a.detail}),
          BackupAlertKind.secondCopy => tr(
              'النسخة الاحتياطية لم تصل إلى الوجهة الثانية ({p0}). تأكد أن القرص موصول؛ تُعاد المحاولة تلقائياً.',
              {'p0': a.detail}),
        };
        return Material(
          color: scheme.errorContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
            child: Row(children: [
              Icon(Icons.save_outlined, color: scheme.onErrorContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  textDirection: TextDirection.rtl,
                  style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () => alert.value = null,
                child: Text(tr('إخفاء')),
              ),
            ]),
          ),
        );
      },
    );
  }
}
