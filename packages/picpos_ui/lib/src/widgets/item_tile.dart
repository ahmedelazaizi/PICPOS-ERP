import 'package:flutter/material.dart';
import '../text_styles.dart';
import '../tokens.dart';

class PicPosItemTile extends StatelessWidget {
  const PicPosItemTile({
    super.key,
    required this.title,
    required this.price,
    required this.onTap,
    this.quantity,
    this.selected = false,
    this.available = true,
  });
  final String title;
  final String price;
  final VoidCallback? onTap;
  final String? quantity;
  final bool selected;
  final bool available;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: available ? 1 : .42,
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(PicPosRadii.tile),
        side: BorderSide(
          color: selected
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: available ? onTap : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: const EdgeInsets.all(PicPosSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.tileTitle,
                  ),
                  Text(
                    price,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.tilePrice,
                  ),
                ],
              ),
            ),
            if (quantity != null)
              PositionedDirectional(
                start: 2,
                top: 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(PicPosRadii.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      quantity!,
                      style: Theme.of(
                        context,
                      ).textTheme.labelSmall!.copyWith(color: Colors.white),
                    ),
                  ),
                ),
              ),
            if (!available)
              const PositionedDirectional(
                end: 2,
                top: 2,
                child: _UnavailableBadge(),
              ),
          ],
        ),
      ),
    ),
  );
}

class _UnavailableBadge extends StatelessWidget {
  const _UnavailableBadge();
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: PicPosTokens.inkSecondary,
      borderRadius: BorderRadius.circular(PicPosRadii.chip),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      child: Text(
        'Unavailable',
        style: Theme.of(
          context,
        ).textTheme.labelSmall!.copyWith(color: Colors.white),
      ),
    ),
  );
}

double picposTileExtent(BuildContext context) {
  final scale = MediaQuery.textScalerOf(context).scale(1);
  return (13 * 1.35 * 2 + 14 * 1.2 + PicPosSpacing.sm * 2 + PicPosSpacing.sm) *
      scale;
}
