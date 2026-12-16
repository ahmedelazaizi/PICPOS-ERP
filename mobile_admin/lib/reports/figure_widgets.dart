import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// One figure with its basis written under it in small text («قبل الضريبة ·
/// الشهر حتى آخر تحديث · <الفرع>»). The label wraps and the figure is a
/// tabular LTR amount, so large text grows the row instead of clipping it.
class FigureLine extends StatelessWidget {
  const FigureLine({
    super.key,
    required this.label,
    required this.value,
    required this.basis,
    this.indent = false,
    this.tone,
  });
  final String label;
  final String value;
  final String basis;

  /// A comparison line (today beside the month) sits one step in.
  final bool indent;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsetsDirectional.only(
        start: indent ? PicPosSpacing.md : 0,
        top: PicPosSpacing.xs,
        bottom: PicPosSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: Text(label, style: tt.bodyLarge)),
              const SizedBox(width: PicPosSpacing.md),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .5,
                ),
                child: AmountText(value, color: tone),
              ),
            ],
          ),
          Text(
            basis,
            style: tt.bodySmall?.copyWith(color: context.picposMuted),
          ),
        ],
      ),
    );
  }
}

/// A report section: its title block, or — when no snapshot of it reached
/// this phone — the same block saying so instead of showing «—» figures.
class ReportBlock extends StatelessWidget {
  const ReportBlock({
    super.key,
    required this.title,
    this.subtitle,
    required this.unavailable,
    required this.children,
  });
  final String title;
  final String? subtitle;

  /// Non-null = the section has no snapshot; shown as the message.
  final String? unavailable;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PicPosBlock(
    title: title,
    subtitle: subtitle,
    child: unavailable != null
        ? Text(
            unavailable!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: context.picposMuted,
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
  );
}
