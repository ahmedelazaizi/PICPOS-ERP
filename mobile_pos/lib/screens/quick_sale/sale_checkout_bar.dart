import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

class SaleCheckoutBar extends StatelessWidget {
  const SaleCheckoutBar({
    super.key,
    required this.total,
    required this.summary,
    required this.label,
    required this.hasItems,
    required this.onCheckout,
    required this.onSummaryTap,
  });
  final String total, summary, label;
  final bool hasItems;
  final VoidCallback? onCheckout;
  final VoidCallback onSummaryTap;

  @override
  Widget build(BuildContext context) => PicPosStickyActionBar(
    summaryKey: hasItems ? const Key('cart.summary') : null,
    onSummaryTap: hasItems ? onSummaryTap : null,
    label: label,
    onPressed: onCheckout,
    // No icon here: at 360dp the two-step action label needs the full width.
    summary: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: PicPosTargets.primary),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Visibility(
            visible: !context.picposKeyboardOpen,
            maintainState: true,
            child: Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.caption,
            ),
          ),
          Text(
            total,
            key: const Key('quickSale.total'),
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.amountHero.copyWith(
              color: Theme.of(context).colorScheme.secondary,
            ),
          ),
        ],
      ),
    ),
  );
}
