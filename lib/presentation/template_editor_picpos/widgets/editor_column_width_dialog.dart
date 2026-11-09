import 'package:flutter/material.dart';

import '../../../core/i18n/tr.dart';

class ColumnWidthDialog extends StatefulWidget {
  const ColumnWidthDialog({
    super.key,
    required this.widthMm,
    required this.tableWidthMm,
  });

  final double widthMm;
  final double tableWidthMm;

  @override
  State<ColumnWidthDialog> createState() => _ColumnWidthDialogState();
}

class _ColumnWidthDialogState extends State<ColumnWidthDialog> {
  late final _controller = TextEditingController(
    text: widget.widthMm.toStringAsFixed(1),
  );
  bool _invalid = false;

  void _submit() {
    final width = double.tryParse(_controller.text);
    if (width == null ||
        !width.isFinite ||
        width <= 0 ||
        width >= widget.tableWidthMm) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.pop(context, width);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(tr('عرض العمود بالمليمتر')),
    content: TextField(
      key: const ValueKey('column-width-mm'),
      controller: _controller,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        suffixText: 'mm',
        errorText: _invalid
            ? tr('أدخل عرضاً أكبر من صفر وأقل من عرض الجدول')
            : null,
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('إلغاء')),
      ),
      FilledButton(onPressed: _submit, child: Text(tr('حفظ'))),
    ],
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
