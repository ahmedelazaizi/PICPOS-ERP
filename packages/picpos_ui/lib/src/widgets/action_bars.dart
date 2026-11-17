import 'package:flutter/material.dart';
import '../keyboard.dart';
import '../text_styles.dart';
import '../tokens.dart';

class PicPosPrimaryButton extends StatelessWidget {
  const PicPosPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: PicPosTargets.primary,
    child: FilledButton.icon(
      onPressed: onPressed,
      icon: icon == null ? const SizedBox.shrink() : Icon(icon),
      label: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.primaryAction.copyWith(color: Colors.white),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: PicPosTokens.successStrong,
        foregroundColor: Colors.white,
        minimumSize: const Size(150, PicPosTargets.primary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PicPosRadii.card),
        ),
      ),
    ),
  );
}

class PicPosQuickAction extends StatelessWidget {
  const PicPosQuickAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.danger = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: PicPosTargets.quick,
    child: OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      label: Text(label, style: Theme.of(context).textTheme.actionLabel),
      style: OutlinedButton.styleFrom(
        foregroundColor: danger
            ? Theme.of(context).colorScheme.error
            : Theme.of(context).colorScheme.onSurface,
        backgroundColor: PicPosTokens.canvas,
        side: BorderSide(
          color: Theme.of(context).colorScheme.outlineVariant,
          width: 1.5,
        ),
        minimumSize: const Size(PicPosTargets.min, PicPosTargets.quick),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(PicPosRadii.card),
        ),
      ),
    ),
  );
}

class PicPosQuickActions extends StatelessWidget {
  const PicPosQuickActions({super.key, required this.actions});
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Visibility(
    visible: !context.picposKeyboardOpen,
    maintainState: true,
    child: Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      padding: const EdgeInsets.all(PicPosSpacing.sm),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < actions.length; i++)
              Padding(
                padding: EdgeInsetsDirectional.only(
                  end: i == actions.length - 1 ? 0 : PicPosSpacing.sm,
                ),
                child: actions[i],
              ),
          ],
        ),
      ),
    ),
  );
}

class PicPosStickyActionBar extends StatelessWidget {
  const PicPosStickyActionBar({
    super.key,
    required this.summary,
    required this.label,
    required this.onPressed,
    this.onSummaryTap,
    this.summaryKey,
    this.icon,
  });
  final Widget summary;
  final String label;
  final VoidCallback? onPressed;
  final VoidCallback? onSummaryTap;
  final Key? summaryKey;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F000000),
            blurRadius: 14,
            offset: Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(PicPosSpacing.md),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: summaryKey,
              onTap: onSummaryTap,
              child: summary,
            ),
          ),
          const SizedBox(width: PicPosSpacing.md),
          Expanded(
            child: PicPosPrimaryButton(
              label: label,
              onPressed: onPressed,
              icon: icon,
            ),
          ),
        ],
      ),
    );
  }
}
