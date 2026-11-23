// حوارا «سبب الإلغاء» و«التأكيد» لشاشتَي طلب البيع وعرض السعر.
import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';

/// يجمع سببَ الإلغاء (إلزاميٌّ، يُسجَّل في سجلّ النشاط). `null` = تراجَع.
Future<String?> showPicPosCancelDialog(
  BuildContext context, {
  required String title,
}) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        key: const Key('picpos_doc_cancel_dialog'),
        title: Text(title),
        content: TextField(
          key: const Key('picpos_doc_cancel_reason'),
          controller: c,
          autofocus: true,
          maxLines: 3,
          maxLength: 300,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: tr('سبب الإلغاء (إلزامي)'),
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            key: const Key('picpos_doc_cancel_back'),
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('تراجع')),
          ),
          FilledButton(
            key: const Key('picpos_doc_cancel_confirm'),
            onPressed: c.text.trim().isEmpty
                ? null
                : () => Navigator.of(ctx).pop(c.text.trim()),
            child: Text(tr('تأكيد الإلغاء')),
          ),
        ],
      ),
    ),
  );
}

/// تأكيدٌ عامّ (مثل «تغيير المخزن» الذي يمسح الأسطر).
Future<bool> showPicPosConfirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('picpos_doc_confirm_dialog'),
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          key: const Key('picpos_doc_confirm_no'),
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(tr('تراجع')),
        ),
        FilledButton(
          key: const Key('picpos_doc_confirm_yes'),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return ok == true;
}