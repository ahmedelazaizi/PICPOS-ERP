import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

/// One KPI tile of the dashboard grid.
typedef DashboardKpi = ({
  String label,
  String value,
  IconData icon,
  PicPosTone tone,
  String? footnote,
});

/// KPI cards in two columns on a phone and four from 840 dp. Each card sizes
/// by its content, so large text or long figures grow it instead of clipping.
class DashboardKpiGrid extends StatelessWidget {
  const DashboardKpiGrid({super.key, required this.kpis});
  final List<DashboardKpi> kpis;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= PicPosBreakpoints.expanded ? 4 : 2;
      final width =
          (constraints.maxWidth - PicPosSpacing.cardGap * (columns - 1)) /
          columns;
      return Wrap(
        spacing: PicPosSpacing.cardGap,
        runSpacing: PicPosSpacing.cardGap,
        children: [
          for (final kpi in kpis)
            SizedBox(
              width: width,
              child: KpiCard(
                label: kpi.label,
                value: kpi.value,
                icon: kpi.icon,
                tone: kpi.tone,
                footnote: kpi.footnote,
              ),
            ),
        ],
      );
    },
  );
}

/// Empty/pairing state inside a scrolling page: no scroll view of its own and
/// no fixed height, so it is as tall as its text at any font scale.
class InlineEmptyState extends StatelessWidget {
  const InlineEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });
  final IconData icon;
  final String title;
  final String? message;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final ink = context.picposBrandInk;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: ink.withValues(alpha: 0.10),
            ),
            child: Padding(
              padding: const EdgeInsets.all(PicPosSpacing.md),
              child: Icon(icon, size: 28, color: ink),
            ),
          ),
          const SizedBox(height: PicPosSpacing.md),
          Text(title, style: tt.titleMedium, textAlign: TextAlign.center),
          if (message != null) ...[
            const SizedBox(height: PicPosSpacing.xs),
            Text(
              message!,
              style: tt.bodyMedium?.copyWith(color: context.picposMuted),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }
}

/// A cash/bank account: the name wraps, the balance is a tabular LTR figure.
class CashAccountRow extends StatelessWidget {
  const CashAccountRow({super.key, required this.name, required this.balance});
  final String name;
  final String balance;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: PicPosTargets.min),
    child: Row(
      children: [
        Expanded(child: Text(name, style: Theme.of(context).textTheme.bodyLarge)),
        const SizedBox(width: PicPosSpacing.md),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .6,
          ),
          child: AmountText(balance),
        ),
      ],
    ),
  );
}
