part of 'party_dialogs.dart';

/// Shows the Excel import/export options dialog.
void showExcelOptionsDialog(
  BuildContext context,
  WidgetRef ref, {
  required bool isExport,
}) {
  showDialog(
    context: context,
    builder: (context) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Row(
          children: [
            Icon(
              isExport
                  ? PhosphorIconsBold.fileArrowUp
                  : PhosphorIconsBold.fileArrowDown,
              color: AppColors.primary,
            ),
            const SizedBox(width: 8),
            Text(isExport ? tr('تصدير قالب Excel') : tr('استيراد من Excel')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                PhosphorIconsBold.user,
                color: AppColors.primary,
              ),
              title:  Text(tr('العملاء')),
              onTap: () {
                Navigator.pop(context);
                if (isExport) {
                  exportPartiesTemplateAction(context, ref, isSupplier: false);
                } else {
                  importPartiesAction(context, ref, isSupplier: false);
                }
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(
                PhosphorIconsBold.truck,
                color: AppColors.warning,
              ),
              title:  Text(tr('الموردين')),
              onTap: () {
                Navigator.pop(context);
                if (isExport) {
                  exportPartiesTemplateAction(context, ref, isSupplier: true);
                } else {
                  importPartiesAction(context, ref, isSupplier: true);
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child:  Text(tr('إلغاء')),
          ),
        ],
      ),
    ),
  );
}
