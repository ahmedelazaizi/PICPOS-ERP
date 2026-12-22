import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';
import 'package:picpos_erp/core/theme/app_colors.dart';
import 'package:picpos_erp/core/widgets/app_toast.dart';
import 'package:picpos_erp/data/services/excel_import_result.dart';

/// How many row errors the result dialog lists (the copy button has all).
const int kImportErrorsShown = 50;

/// Toast style for an import result. A run with ANY row error is never
/// success-styled (green): QA saw «0 جديد، 1 تحديث، 353 أخطاء» in green.
ToastType importToastType(ImportResult r) {
  if (r.errors > 0) return r.success ? ToastType.warning : ToastType.error;
  if (r.success && r.warnings.isNotEmpty) return ToastType.warning;
  return r.success ? ToastType.success : ToastType.error;
}

/// Shows the import outcome: a toast, plus — when rows failed — a dialog
/// listing the first [kImportErrorsShown] row errors with a copy button.
Future<void> showImportResultFeedback(
  BuildContext context,
  ImportResult result,
) async {
  AppToast.show(context, result.message, type: importToastType(result));
  if ((result.errors <= 0 || result.rowErrors.isEmpty) &&
      result.warnings.isEmpty) {
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (_) => ImportErrorsDialog(result: result),
  );
}

class ImportErrorsDialog extends StatelessWidget {
  const ImportErrorsDialog({super.key, required this.result});

  final ImportResult result;

  @override
  Widget build(BuildContext context) {
    final all = result.rowErrors;
    final shown = all.take(kImportErrorsShown).toList();
    final warnings = result.warnings;
    final shownWarnings = warnings.take(kImportErrorsShown).toList();
    return Directionality(
      textDirection: Directionality.of(context),
      child: AlertDialog(
        title: Row(
          children: [
            const Icon(PhosphorIconsBold.warning, color: AppColors.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                all.isEmpty
                    ? tr('تنبيهات استيراد الأصناف')
                    : tr('أخطاء استيراد الأصناف'),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 560,
          height: math.min(
            420,
            90.0 + (shown.length + shownWarnings.length) * 52 +
                (shownWarnings.isEmpty ? 0 : 40),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(result.message),
              const SizedBox(height: 4),
              if (all.isNotEmpty)
                Text(
                  tr('عرض أول {p0} من {p1} خطأ', {
                    'p0': shown.length,
                    'p1': all.length,
                  }),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const Divider(),
              Expanded(
                child: ListView(
                  children: [
                    for (var i = 0; i < shown.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      ListTile(
                        dense: true,
                        key: ValueKey('import_error_$i'),
                        title: Text(
                          tr('الصف {p0} · {p1}', {
                            'p0': shown[i].row,
                            'p1': [shown[i].code, shown[i].name]
                                .where((s) => s.isNotEmpty)
                                .join(' · '),
                          }),
                        ),
                        subtitle: Text(shown[i].reason),
                      ),
                    ],
                    if (shownWarnings.isNotEmpty) ...[
                      const Divider(),
                      Text(
                        tr('تنبيهات ({p0}) — استُوردت الصفوف دون المشكلة المذكورة', {
                          'p0': warnings.length,
                        }),
                        key: const ValueKey('import_warnings_title'),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      for (var i = 0; i < shownWarnings.length; i++)
                        ListTile(
                          dense: true,
                          key: ValueKey('import_warning_$i'),
                          title: Text(
                            tr('الصف {p0} · {p1}', {
                              'p0': shownWarnings[i].row,
                              'p1': [shownWarnings[i].code, shownWarnings[i].name]
                                  .where((s) => s.isNotEmpty)
                                  .join(' · '),
                            }),
                          ),
                          subtitle: Text(shownWarnings[i].message),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton.icon(
            key: const ValueKey('import_errors_copy'),
            icon: const Icon(PhosphorIconsBold.copy, size: IconScale.action),
            label: Text(tr('نسخ الأخطاء')),
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(
                  text: [...all.map((e) => e.toLine()), ...warnings.map((e) => e.toLine())].join('\n'),
                ),
              );
              if (context.mounted) {
                AppToast.show(context, tr('تم نسخ الأخطاء'),
                    type: ToastType.info);
              }
            },
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('إغلاق')),
          ),
        ],
      ),
    );
  }
}
