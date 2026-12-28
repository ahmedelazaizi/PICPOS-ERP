// The confirmation of «حذف مصروف سابق», now with the mandatory reason: the host
// refuses an expense cancel / reversal without one (S-EXP).
import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';

/// Asks for the delete reason. Returns the trimmed reason, or `null` when the
/// user cancels. The delete button stays disabled while the reason is blank, so
/// no request is ever built without one.
Future<String?> showExpenseDeleteReasonDialog(
  BuildContext context, {
  required String amountText,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ReasonDialog(amountText: amountText),
  );
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.amountText});
  final String amountText;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filled = _reason.text.trim().isNotEmpty;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(tr('تأكيد حذف المصروف')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr(
              'هل أنت متأكد من حذف سند مصروف {p0} {p1}؟\nسيتم إرجاع المبلغ للخزنة.',
              {
                'p0': widget.amountText,
                'p1': AppConstants.currencySymbolEn,
              },
            )),
            const SizedBox(height: 12),
            TextField(
              key: const Key('expense_delete_reason'),
              controller: _reason,
              autofocus: true,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: tr('سبب الحذف (إلزامي)'),
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('expense_delete_cancel'),
            onPressed: () => Navigator.pop(context),
            child: Text(tr('إلغاء')),
          ),
          ElevatedButton(
            key: const Key('expense_delete_confirm'),
            onPressed: filled
                ? () => Navigator.pop(context, _reason.text.trim())
                : null,
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: Text(tr('حذف')),
          ),
        ],
      ),
    );
  }
}
