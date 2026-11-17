import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

/// مفتاح «عكس الملصق أفقياً (مرآة)» — يؤثر على الطباعة فقط، لا على المعاينة.
class LabelMirrorSwitch extends StatelessWidget {
  const LabelMirrorSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: const Key('label_mirror_switch'),
    contentPadding: EdgeInsets.zero,
    dense: true,
    value: value,
    onChanged: onChanged,
    title: Text(tr('عكس الملصق أفقياً (مرآة)')),
    subtitle: Text(
      tr(
        'فعّله فقط إن كان تعريف الطابعة يطبع الباركود معكوساً. يؤثر على الطباعة فقط وليس على المعاينة.',
      ),
    ),
  );
}
