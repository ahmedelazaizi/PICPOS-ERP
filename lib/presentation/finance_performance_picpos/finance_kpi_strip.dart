// شريطُ بطاقات الأداء المالي الأربع: صافي المبيعات · الربح الإجمالي ·
// النقدية والبنوك · الضريبة المستحقة. كلُّ بطاقةٍ تعالج تحميلها وخطأها وقفلَها
// وصفرَها بنفسها (الحالاتُ من `FinanceAsync` نفسِه كي لا تختلف).
//
// المصدرُ مزوِّدٌ واحدٌ محروس (`financeSummaryProvider`) — لا قراءةَ مباشرةً من
// `dashboardKpiProvider` ولا من DAOs.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/finance_dashboard_providers.dart';
import '../../domain/models/finance_dashboard_models.dart';
import '../picpos_shell/picpos_surface.dart';
import 'finance_format.dart';
import 'finance_section.dart';

class FinanceKpiStrip extends ConsumerWidget {
  const FinanceKpiStrip({super.key});

  static const double _minTileWidth = 170;
  static const double _gap = 13;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(financeSummaryProvider);
    void retry() => ref.invalidate(financeSummaryProvider);

    Widget card({
      required IconData icon,
      required String label,
      required Color tint,
      required String Function(FinanceSummary s) value,
      required String Function(FinanceSummary s) sub,
      required bool Function(FinanceSummary s) isZero,
    }) =>
        _KpiCard(
          icon: icon,
          label: label,
          tint: tint,
          summary: summary,
          onRetry: retry,
          value: value,
          sub: sub,
          isZero: isZero,
        );

    final cards = [
      card(
        icon: PhosphorIconsBold.receipt,
        label: tr('صافي المبيعات'),
        tint: AppColors.primary,
        value: (s) => fmtMoney(s.netSales),
        sub: (s) => '${tr('عدد الفواتير')}: ${s.invoiceCount}',
        isZero: (s) => s.netSales == 0 && s.invoiceCount == 0,
      ),
      card(
        icon: PhosphorIconsBold.trendUp,
        label: tr('الربح الإجمالي'),
        tint: AppColors.success,
        value: (s) => fmtMoney(s.grossProfit),
        sub: (s) => tr('هامش الربح الإجمالي {p0}',
            {'p0': '${s.grossMargin.toStringAsFixed(1)}%'}),
        isZero: (s) => s.grossProfit == 0 && s.netSales == 0,
      ),
      card(
        icon: PhosphorIconsBold.bank,
        label: tr('إجمالي النقدية والبنوك'),
        tint: AppColors.info,
        value: (s) => fmtMoney(s.cashBank.total),
        sub: (s) => '${tr('النقدية')} ${fmtAmount(s.cashBank.cash)}'
            ' · ${tr('البنوك')} ${fmtAmount(s.cashBank.bank)}',
        isZero: (s) => s.cashBank.total == 0,
      ),
      card(
        icon: PhosphorIconsBold.percent,
        label: tr('الضريبة المستحقة'),
        tint: AppColors.warning,
        value: (s) => fmtMoney(s.outputVatNet),
        sub: (s) => tr('ضريبة مخرجات صافية للفترة'),
        isZero: (s) => s.outputVatNet == 0,
      ),
    ];

    return LayoutBuilder(builder: (context, c) {
      final maxW = c.maxWidth.isFinite ? c.maxWidth : _minTileWidth;
      var perRow = ((maxW + _gap) / (_minTileWidth + _gap)).floor();
      perRow = perRow.clamp(1, cards.length);
      final tileW = (maxW - _gap * (perRow - 1)) / perRow;
      return Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [for (final k in cards) SizedBox(width: tileW, child: k)],
      );
    });
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.icon,
    required this.label,
    required this.tint,
    required this.summary,
    required this.onRetry,
    required this.value,
    required this.sub,
    required this.isZero,
  });

  final IconData icon;
  final String label;
  final Color tint;
  final AsyncValue<FinanceResult<FinanceSummary>> summary;
  final VoidCallback onRetry;
  final String Function(FinanceSummary) value;
  final String Function(FinanceSummary) sub;
  final bool Function(FinanceSummary) isZero;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 104),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(14),
      ),
      foregroundDecoration: BoxDecoration(
        // الحدُّ الجانبيُّ الملوَّن — يحترم RTL عبر `BorderDirectional`.
        border: BorderDirectional(start: BorderSide(color: tint, width: 3)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: finReadable(context, tint)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: FontScale.compat115,
                    fontWeight: FontWeight.w700,
                    color: context.picposMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          summary.when(
            loading: () => const FinanceSkeleton(height: 44, lines: 2),
            error: (_, _) => FinanceErrorTile(onRetry: onRetry, height: 44),
            data: (r) => switch (r) {
              FinanceLocked<FinanceSummary>() =>
                const FinanceLockedTile(compact: true),
              FinanceData<FinanceSummary>(:final value) =>
                _values(context, value),
            },
          ),
        ],
      ),
    );
  }

  Widget _values(BuildContext context, FinanceSummary s) {
    final zero = isZero(s);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // `FittedBox` لا قصَّ بـ«…»: رقمٌ مالي مقطوعٌ أسوأُ من مصغَّر.
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            value(s),
            maxLines: 1,
            style: TextStyle(
              fontSize: FontScale.emphasisMedium,
              fontWeight: FontWeight.w800,
              height: 1.1,
              color: zero ? context.picposMuted : context.picposText,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          zero ? tr('لا بيانات') : sub(s),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: FontScale.micro,
            fontWeight: FontWeight.w600,
            color: context.picposMuted,
          ),
        ),
      ],
    );
  }
}
