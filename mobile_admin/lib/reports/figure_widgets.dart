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

/// The empty slot of the 30-day sales chart. It is built and tested but shown
/// only behind `kShowSalesTrend`, until the cloud serves the daily history.
class SalesTrendSection extends StatelessWidget {
  const SalesTrendSection({
    super.key,
    required this.title,
    required this.points,
    required this.emptyLabel,
  });
  final String title;

  /// Daily sales, oldest first.
  final List<double> points;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final peak = points.fold<double>(0, (a, b) => b > a ? b : a);
    return PicPosBlock(
      title: title,
      child: points.isEmpty || peak <= 0
          ? Text(emptyLabel)
          : SizedBox(
              height: 96,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final p in points)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: FractionallySizedBox(
                          heightFactor: (p / peak).clamp(0.02, 1.0),
                          child: ColoredBox(color: context.picposBrandInk),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
