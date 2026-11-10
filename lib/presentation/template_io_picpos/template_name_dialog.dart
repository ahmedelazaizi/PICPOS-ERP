// حوارُ اسمِ قالب — إعادةُ التسمية وحفظٌ باسم يتشاركانه.
//
// الاسمُ يُفحص عند الضغط لا عند الكتابة (الفحصُ يقرأ القاعدة)، والخطأُ يظهر
// تحت الحقل والحوارُ مفتوح — لا يُغلق ثم يشتكي.

import 'package:flutter/material.dart';

import '../../core/i18n/tr.dart';
import '../../services/template_io/template_io_service.dart';

/// يُرجع الاسمَ بعد أن يقبله [validate]، أو `null` عند الإلغاء.
Future<String?> showTemplateNameDialog(
  BuildContext context, {
  required String title,
  required String initial,
  required String confirmLabel,
  required Future<String> Function(String raw) validate,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TemplateNameDialog(
    title: title,
    initial: initial,
    confirmLabel: confirmLabel,
    validate: validate,
  ),
);

class _TemplateNameDialog extends StatefulWidget {
  const _TemplateNameDialog({
    required this.title,
    required this.initial,
    required this.confirmLabel,
    required this.validate,
  });

  final String title;
  final String initial;
  final String confirmLabel;
  final Future<String> Function(String raw) validate;

  @override
  State<_TemplateNameDialog> createState() => _TemplateNameDialogState();
}

class _TemplateNameDialogState extends State<_TemplateNameDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial,
  );
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final name = await widget.validate(_ctrl.text);
      if (mounted) Navigator.of(context).pop(name);
    } on TemplateNameException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 360,
          child: TextField(
            key: const Key('template-name-field'),
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              labelText: tr('اسم القالب'),
              errorText: _error,
            ),
          ),
        ),
        actions: [
          TextButton(
            key: const Key('template-name-cancel'),
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('إلغاء')),
          ),
          FilledButton(
            key: const Key('template-name-confirm'),
            onPressed: _busy ? null : _submit,
            child: Text(widget.confirmLabel),
          ),
        ],
      ),
    );
  }
}
