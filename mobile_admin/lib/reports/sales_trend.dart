import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import 'report_data.dart';
import 'trend_data.dart';

/// «مبيعات آخر 30 يوماً»: one bar per day from the signed daily `kpi.today`
/// history, with the values written under the chart. It reads the history
/// itself (one request per scope) and stays hidden until a usable answer
/// arrives — also against a cloud without the history.
class SalesTrendSection extends StatefulWidget {
  const SalesTrendSection({
    super.key,
    required this.session,
    required this.scope,
    required this.t,
    required this.data,
  });
  final AdminSession session;
  final String scope;
  final Tr t;
  final ReportData data;

  @override
  State<SalesTrendSection> createState() => _SalesTrendSectionState();
}

class _SalesTrendSectionState extends State<SalesTrendSection> {
  TrendData? _trend;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(SalesTrendSection old) {
    super.didUpdateWidget(old);
    if (old.scope != widget.scope) {
      _trend = null;
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final scope = widget.scope;
    final s = widget.session;
    final trend = await loadSalesTrend(
      client: s.client,
      verifier: s.verifier,
      scope: scope,
      now: s.snapshots?.serverTime ?? DateTime.now(),
    );
    if (mounted && scope == widget.scope) setState(() => _trend = trend);
  }

  @override
  Widget build(BuildContext context) {
    final trend = _trend;
    if (trend == null) return const SizedBox.shrink();
    final t = widget.t;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.picposMuted,
    );
    final basis =
        '${t('rpTrendBasis')} · ${widget.data.scopeLabel(widget.scope, t)}';
    final present = [
      for (final d in trend.days) ?d,
    ];
    final peak = present.fold<double>(0, (a, d) => d.value > a ? d.value : a);
    return Padding(
      padding: const EdgeInsets.only(top: PicPosSpacing.lg),
      child: PicPosBlock(
        title: t('rpTrendTitle'),
        subtitle: basis,
        child: trend.isEmpty
            ? Text(
                key: const Key('trend.noData'),
                t('rpTrendNoData'),
                style: muted,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ExcludeSemantics(
                    child: SizedBox(
                      height: 96,
                      child: Row(
                        key: const Key('trend.chart'),
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (final d in trend.days)
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 1),
                                child: d == null
                                    ? const SizedBox.shrink()
                                    : FractionallySizedBox(
                                        heightFactor: peak <= 0
                                            ? 0.02
                                            : (d.value / peak).clamp(0.02, 1.0),
                                        child: ColoredBox(
                                          key: Key('trend.bar.${d.day}'),
                                          color: context.picposBrandInk,
                                        ),
                                      ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: PicPosSpacing.xs),
                  Text(t('rpTrendGapNote'), style: muted),
                  if (trend.unverified > 0)
                    Text(t('rpTrendUnverified', {'n': trend.unverified}), style: muted),
                  const SizedBox(height: PicPosSpacing.sm),
                  for (final d in present.reversed)
                    Padding(
                      key: Key('trend.value.${d.day}'),
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        children: [
                          Expanded(child: Text(d.day, textDirection: TextDirection.ltr)),
                          AmountText(d.text),
                        ],
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
