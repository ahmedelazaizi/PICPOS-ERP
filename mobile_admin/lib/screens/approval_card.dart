import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// Approve / reject button of an approval card. Presentation only: the page
/// passes the handler, so the signing flow stays where it was.
class ApprovalDecisionButton extends StatelessWidget {
  const ApprovalDecisionButton.approve({
    super.key,
    required this.label,
    required this.onPressed,
  }) : approve = true;

  const ApprovalDecisionButton.reject({
    super.key,
    required this.label,
    required this.onPressed,
  }) : approve = false;

  final String label;
  final VoidCallback? onPressed;
  final bool approve;

  @override
  Widget build(BuildContext context) {
    const minimum = Size(PicPosTargets.min, PicPosTargets.min);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(PicPosRadii.button),
    );
    if (approve) {
      return FilledButton.icon(
        onPressed: onPressed,
        icon: const Icon(Icons.check_circle_outline),
        label: Text(label),
        style: FilledButton.styleFrom(
          backgroundColor: PicPosTokens.successStrong,
          // White on the fixed success fill, in light and dark alike.
          foregroundColor: PicPosTokens.card,
          minimumSize: minimum,
          shape: shape,
        ),
      );
    }
    final error = Theme.of(context).colorScheme.error;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: const Icon(Icons.cancel_outlined),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: error,
        side: BorderSide(color: error, width: 1.5),
        minimumSize: minimum,
        shape: shape,
      ),
    );
  }
}

/// One approval request: summary and amount on top, the reference/status line
/// below, the actions underneath. Nothing has a fixed height and every text
/// wraps, so the card holds at a 1.3 font scale; from 600 dp the actions move
/// to the end of the same row.
class ApprovalCard extends StatelessWidget {
  const ApprovalCard({
    super.key,
    required this.title,
    required this.meta,
    required this.actions,
    this.amount,
    this.busy = false,
  });

  final String title;
  final String meta;
  final String? amount;
  final bool busy;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final titleText = Text(title, style: tt.titleSmall);
    final metaText = Text(
      meta,
      style: tt.bodyMedium?.copyWith(color: context.picposMuted),
    );
    final amountText = amount == null || amount!.isEmpty
        ? null
        : ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .5,
            ),
            child: AmountText(amount!, style: tt.titleMedium),
          );
    final spinner = busy
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : null;
    final buttons = actions.isEmpty
        ? null
        : Wrap(
            spacing: PicPosSpacing.sm,
            runSpacing: PicPosSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: actions,
          );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(PicPosSpacing.md),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= PicPosBreakpoints.medium) {
              return Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titleText,
                        const SizedBox(height: PicPosSpacing.xs),
                        metaText,
                      ],
                    ),
                  ),
                  if (amountText != null) ...[
                    const SizedBox(width: PicPosSpacing.md),
                    amountText,
                  ],
                  if (spinner != null) ...[
                    const SizedBox(width: PicPosSpacing.md),
                    spinner,
                  ],
                  if (buttons != null) ...[
                    const SizedBox(width: PicPosSpacing.md),
                    buttons,
                  ],
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleText),
                    if (amountText != null) ...[
                      const SizedBox(width: PicPosSpacing.md),
                      amountText,
                    ],
                    if (spinner != null) ...[
                      const SizedBox(width: PicPosSpacing.sm),
                      spinner,
                    ],
                  ],
                ),
                const SizedBox(height: PicPosSpacing.xs),
                metaText,
                if (buttons != null) ...[
                  const SizedBox(height: PicPosSpacing.sm),
                  buttons,
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
