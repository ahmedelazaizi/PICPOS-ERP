import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../../l10n/strings.dart';

/// Display only. All arithmetic and rounding stay in PosInvoiceCalculator.
class SaleTotalsPanel extends StatelessWidget {
  const SaleTotalsPanel({
    super.key,
    required this.preview,
    required this.formatMoney,
    required this.estimated,
  });
  final Map<String, Object?> preview;
  final String Function(Object?) formatMoney;
  final bool estimated;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return PicPosTotalsPanel(
      rows: [
        for (final key in ['subtotal', 'discount', 'tax'])
          if (key != 'discount' || (preview[key] as num? ?? 0) > 0)
            PicPosTotalsRow(
              label: t(key),
              value: formatMoney(preview[key]),
              color: key == 'discount'
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
      ],
      totalLabel: t('total'),
      total: formatMoney(preview['total']),
      estimateLabel: estimated ? t('estimatedTotal') : null,
    );
  }
}
