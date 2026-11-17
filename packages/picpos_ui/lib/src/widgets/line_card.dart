import 'package:flutter/material.dart';
import '../text_styles.dart';
import '../tokens.dart';

class PicPosQtyStepper extends StatelessWidget {
  const PicPosQtyStepper({
    super.key,
    required this.quantity,
    required this.onDecrease,
    required this.onIncrease,
    this.onQuantityTap,
  });
  final String quantity;
  final VoidCallback onDecrease;
  final VoidCallback onIncrease;
  final VoidCallback? onQuantityTap;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _step(context, Icons.remove, onDecrease),
      SizedBox(
        width: PicPosTargets.min,
        height: PicPosTargets.min,
        child: TextButton(
          onPressed: onQuantityTap,
          child: Text(quantity, style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
      _step(context, Icons.add, onIncrease),
    ],
  );

  Widget _step(BuildContext context, IconData icon, VoidCallback action) =>
      SizedBox(
        width: PicPosTargets.min,
        height: PicPosTargets.min,
        child: IconButton(
          onPressed: action,
          icon: Icon(icon),
          style: IconButton.styleFrom(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PicPosRadii.chip),
            ),
          ),
        ),
      );
}

class PicPosLineCard extends StatelessWidget {
  const PicPosLineCard({
    super.key,
    required this.title,
    required this.meta,
    required this.total,
    this.onRemove,
    this.trailing,
    this.quantity,
    this.onDecrease,
    this.onIncrease,
    this.onQuantityTap,
  });
  final String title;
  final String meta;
  final String total;
  final VoidCallback? onRemove;
  final Widget? trailing;
  final String? quantity;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;
  final VoidCallback? onQuantityTap;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(PicPosSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              trailing ??
                  (onRemove == null
                      ? const SizedBox.shrink()
                      : SizedBox(
                          width: PicPosTargets.min,
                          height: PicPosTargets.min,
                          child: IconButton(
                            onPressed: onRemove,
                            icon: const Icon(Icons.delete_outline),
                            style: IconButton.styleFrom(
                              backgroundColor: contextColor(context),
                              foregroundColor: Theme.of(
                                context,
                              ).colorScheme.error,
                            ),
                          ),
                        )),
            ],
          ),
          const SizedBox(height: PicPosSpacing.xs),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.lineMeta,
                ),
              ),
              if (quantity != null && onDecrease != null && onIncrease != null)
                PicPosQtyStepper(
                  quantity: quantity!,
                  onDecrease: onDecrease!,
                  onIncrease: onIncrease!,
                  onQuantityTap: onQuantityTap,
                ),
              const SizedBox(width: PicPosSpacing.xs),
              Text(
                total,
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.lineMeta,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

Color contextColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? PicPosTokens.errorSurfaceDark
    : PicPosTokens.errorSurface;

class PicPosTotalsPanel extends StatelessWidget {
  const PicPosTotalsPanel({
    super.key,
    required this.rows,
    required this.totalLabel,
    required this.total,
    this.estimateLabel,
  });
  final List<PicPosTotalsRow> rows;
  final String totalLabel;
  final String total;
  final String? estimateLabel;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(PicPosSpacing.md),
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.label,
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(color: row.color),
                    ),
                  ),
                  Text(
                    row.value,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(
                      context,
                    ).textTheme.lineMeta.copyWith(color: row.color),
                  ),
                ],
              ),
            ),
          Divider(color: Theme.of(context).colorScheme.outlineVariant),
          Row(
            children: [
              Expanded(
                child: Text(
                  totalLabel,
                  style: Theme.of(context).textTheme.amountTotal,
                ),
              ),
              if (estimateLabel != null)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: PicPosSpacing.xs,
                  ),
                  child: Text(
                    estimateLabel!,
                    style: Theme.of(context).textTheme.labelSmall!.copyWith(
                      color: PicPosTokens.onWarningSurface,
                      backgroundColor: PicPosTokens.warningSurface,
                    ),
                  ),
                ),
              Text(
                total,
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.amountTotal,
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class PicPosTotalsRow {
  const PicPosTotalsRow({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;
}
