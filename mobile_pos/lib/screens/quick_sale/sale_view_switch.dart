import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../../l10n/strings.dart';

class SaleViewSwitch extends StatelessWidget {
  const SaleViewSwitch({
    super.key,
    required this.invoice,
    required this.count,
    required this.onChanged,
  });
  final bool invoice;
  final int count;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return PicPosSegmentedTabs(
      labels: [
        t('viewItems'),
        t('viewInvoice', {'count': '$count'}),
      ],
      selectedIndex: invoice ? 1 : 0,
      onSelected: (index) => onChanged(index == 1),
    );
  }
}
