import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';

/// One item of the lookup result: name, codes, and the stock per warehouse
/// (or the blind / saved-result / no-stock notice). Display only: the figures
/// are the office's, passed through unchanged.
class LookupItemCard extends StatelessWidget {
  const LookupItemCard({super.key, required this.item, required this.cached});
  final WhItem item;

  /// The item came from the saved catalog: no stock figures, say so.
  final bool cached;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final tt = Theme.of(context).textTheme;
    final muted = tt.bodyMedium?.copyWith(color: context.picposMuted);
    final stock = cached ? const <WhStockLine>[] : item.stock;
    return Card(
      margin: const EdgeInsets.only(bottom: PicPosSpacing.md),
      child: Padding(
        padding: const EdgeInsets.all(PicPosSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(item.name, style: tt.titleMedium),
          Text('${item.code}${item.barcode == null ? '' : ' · ${item.barcode}'}', textDirection: TextDirection.ltr, style: muted),
          const SizedBox(height: PicPosSpacing.sm),
          if (cached) Text(t('searchSavedResults'), style: muted),
          if (!cached && item.stock.isEmpty) Text(t('noStockInScope'), style: muted),
          for (final s in stock)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.xs),
              child: Row(children: [
                Expanded(child: Text(t('stockIn', {'wh': s.warehouse ?? '${s.warehouseId}'}), style: tt.bodyMedium)),
                s.blind
                    ? Text(t('blindQty'), key: const Key('lookup.blind'), style: tt.bodyMedium)
                    : Text(s.quantity, textDirection: TextDirection.ltr, style: tt.titleMedium),
              ]),
            ),
        ]),
      ),
    );
  }
}
