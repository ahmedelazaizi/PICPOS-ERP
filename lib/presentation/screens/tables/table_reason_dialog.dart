import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';

/// يؤكّد هدماً ويأخذ سببَه. يعيد السببَ (فارغاً إن لم يُكتب ولم يكن [required])،
/// أو `null` عند التراجع.
Future<String?> askTableReason(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  bool required = true,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TableReasonDialog(
          title: title, message: message, confirm: confirm, required: required),
    );

class _TableReasonDialog extends StatefulWidget {
  const _TableReasonDialog({
    required this.title,
    required this.message,
    required this.confirm,
    required this.required,
  });

  final String title;
  final String message;
  final String confirm;
  final bool required;

  @override
  State<_TableReasonDialog> createState() => _TableReasonDialogState();
}

class _TableReasonDialogState extends State<_TableReasonDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return Directionality(
      textDirection:
          uiLocaleCode == 'en' ? TextDirection.ltr : TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.message),
              const SizedBox(height: 12),
              TextField(
                key: const Key('table_reason'),
                controller: _reason,
                autofocus: true,
                maxLength: 200,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                    labelText: widget.required
                        ? tr('السبب (إلزامي)')
                        : tr('السبب (اختياري)')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('تراجع')),
          ),
          ElevatedButton(
            key: const Key('table_reason_confirm'),
            onPressed: widget.required && text.isEmpty
                ? null
                : () => Navigator.pop(context, text),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.error),
            child: Text(widget.confirm),
          ),
        ],
      ),
    );
  }
}
