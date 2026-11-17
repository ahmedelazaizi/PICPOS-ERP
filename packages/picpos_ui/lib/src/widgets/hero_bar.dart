import 'package:flutter/material.dart';
import '../theme.dart';
import '../tokens.dart';

class PicPosHeaderAction extends StatelessWidget {
  const PicPosHeaderAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.badge,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final String? badge;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: PicPosTargets.min,
    height: PicPosTargets.min,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          tooltip: label,
          onPressed: onPressed,
          icon: Icon(icon, color: Colors.white),
          style: IconButton.styleFrom(
            backgroundColor: Colors.white.withValues(alpha: .16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PicPosRadii.chip),
            ),
          ),
        ),
        if (badge != null)
          PositionedDirectional(
            start: -3,
            top: -3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: PicPosTokens.warning,
                borderRadius: BorderRadius.circular(PicPosRadii.pill),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Text(
                  badge!,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall!.copyWith(color: PicPosTokens.ink),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class PicPosHeroBar extends StatelessWidget {
  const PicPosHeroBar({
    super.key,
    required this.title,
    this.status,
    this.actions = const [],
  });
  final String title;
  final Widget? status;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(gradient: context.picposHeaderGradient),
    padding: const EdgeInsetsDirectional.symmetric(
      horizontal: PicPosSpacing.md,
      vertical: PicPosSpacing.xs,
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(color: Colors.white),
          ),
        ),
        if (status != null) ...[
          status!,
          const SizedBox(width: PicPosSpacing.sm),
        ],
        ...actions,
      ],
    ),
  );
}
