// مخطّطا «الأداء المالي»: الأعمدةُ المجمَّعة (المبيعات مقابل الربح الإجمالي، آخر
// ٦ أشهرٍ من المستندات — قرارُ المالك Q7) ودونات تركيب المصروفات (أكبر ٥ + أخرى).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/design_system/type_scale.dart';
import '../../core/i18n/tr.dart';
import '../../core/permissions/permission_codes.dart';
import '../../core/theme/app_colors.dart';
import '../../data/providers/auth_providers.dart' show hasPermissionProvider;
import '../../data/providers/finance_dashboard_providers.dart';
import '../../domain/models/finance_dashboard_models.dart';
import '../dashboard_picpos/widgets/picpos_donut.dart';
import '../picpos_shell/picpos_grouped_bar_chart.dart';
import '../picpos_shell/picpos_surface.dart';
import 'finance_format.dart';
import 'finance_section.dart';

/// يحرس بطاقةَ مخطّطٍ بـ`dashboard_chart` (فوق `dashboard_finance_view` للشاشة).
/// بلا الصلاحيّة (أو أثناء الفحص/عند فشله) تظهر البطاقةُ بعنوانها وقفلٍ «غير
/// متاح»، ولا يُبنى [builder] فلا يُراقَب مزوّدٌ ماليّ ولا يجري استعلام.
class _ChartPermissionGate extends ConsumerWidget {
  const _ChartPermissionGate({
    required this.title,
    required this.icon,
    required this.builder,
  });

  final String title;
  final IconData icon;
  final Widget Function(WidgetRef ref) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allowed = ref.watch(
      hasPermissionProvider(PermissionCodes.dashboardChart),
    );
    // الانتظارُ هيكلُ تحميلٍ (لا وميضَ قفل)، والفشلُ يُقفِل: لا يُفتح مخطّطٌ
    // قبل تأكّد الصلاحيّة.
    if (allowed.isLoading && !allowed.hasValue && !allowed.hasError) {
      return FinanceCard(
        title: title,
        icon: icon,
        child: const FinanceSkeleton(),
      );
    }
    if (allowed.asData?.value != true) {
      return FinanceCard(
        title: title,
        icon: icon,
        child: const FinanceLockedTile(),
      );
    }
    return builder(ref);
  }
}

class FinanceMonthlyChartCard extends StatelessWidget {
  const FinanceMonthlyChartCard({super.key});

  @override
  Widget build(BuildContext context) => _ChartPermissionGate(
        title: tr('الأداء المالي حسب الفترة'),
        icon: PhosphorIconsBold.chartBar,
        builder: (ref) => _monthly(context, ref),
      );

  Widget _monthly(BuildContext context, WidgetRef ref) {
    final salesColor = context.picposBrandInk;
    const profitColor = AppColors.success;
    return FinanceCard(
      title: tr('الأداء المالي حسب الفترة'),
      icon: PhosphorIconsBold.chartBar,
      child: FinanceAsync<List<MonthlyFinancePoint>>(
        value: ref.watch(financeMonthlyProvider),
        onRetry: () => ref.invalidate(financeMonthlyProvider),
        height: 230,
        emptyLabel: tr('لا بيانات'),
        isEmpty: (pts) => pts.every((p) => p.sales == 0 && p.grossProfit == 0),
        builder: (pts) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                _LegendDot(color: salesColor, label: tr('المبيعات')),
                _LegendDot(color: profitColor, label: tr('الربح الإجمالي')),
              ],
            ),
            const SizedBox(height: 10),
            PicPosGroupedBarChart(
              groups: [
                for (final p in pts)
                  PicPosBarGroup(label: p.month, a: p.sales, b: p.grossProfit),
              ],
              labelA: tr('المبيعات'),
              labelB: tr('الربح الإجمالي'),
              colorA: salesColor,
              colorB: profitColor,
              format: (v) => v.abs() >= 1000 ? fmtCompact(v) : fmtAmount(v),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(fontSize: FontScale.compat115, color: context.picposSecondary)),
        ],
      );
}

class FinanceExpenseCard extends StatelessWidget {
  const FinanceExpenseCard({super.key});

  static const _palette = [
    AppColors.primary,
    AppColors.success,
    AppColors.warning,
    AppColors.info,
    AppColors.error,
    Color(0xFF8B5CF6), // بنفسجيّ: `AppColors.secondary` داكنٌ يختفي في الوضع الغامق
  ];

  /// الشريحةُ التي تجمع الباقي تأتي من الخدمة بالعربيّة؛ تُترجَم عند العرض.
  static String _name(ExpenseSlice s) =>
      s.name == 'أخرى' ? tr('أخرى') : trData(s.name);

  @override
  Widget build(BuildContext context) => _ChartPermissionGate(
        title: tr('تركيب المصروفات'),
        icon: PhosphorIconsBold.chartDonut,
        builder: (ref) => _expenses(ref),
      );

  Widget _expenses(WidgetRef ref) {
    return FinanceCard(
      title: tr('تركيب المصروفات'),
      icon: PhosphorIconsBold.chartDonut,
      child: FinanceAsync<List<ExpenseSlice>>(
        value: ref.watch(financeExpensesProvider),
        onRetry: () => ref.invalidate(financeExpensesProvider),
        height: 170,
        emptyLabel: tr('لا بيانات'),
        isEmpty: (s) => s.isEmpty,
        builder: (slices) {
          final total = slices.fold<double>(0, (a, s) => a + s.amount);
          final donut = PicPosDonut(
            size: 140,
            centerValue: fmtCompact(total),
            centerLabel: tr('الإجمالي'),
            segments: [
              for (var i = 0; i < slices.length; i++)
                PicPosDonutSegment(
                  label: _name(slices[i]),
                  value: slices[i].amount,
                  color: _palette[i % _palette.length],
                ),
            ],
          );
          final legend = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < slices.length; i++)
                _LegendRow(
                  color: _palette[i % _palette.length],
                  name: _name(slices[i]),
                  amount: fmtAmount(slices[i].amount),
                  percent: '${slices[i].percent.toStringAsFixed(0)}%',
                ),
            ],
          );
          return LayoutBuilder(builder: (context, c) {
            if (c.maxWidth >= 340) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  donut,
                  const SizedBox(width: 16),
                  Expanded(child: legend),
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [donut, const SizedBox(height: 12), legend],
            );
          });
        },
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.name,
    required this.amount,
    required this.percent,
  });

  final Color color;
  final String name;
  final String amount;
  final String percent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: FontScale.caption, color: context.picposText)),
            ),
            const SizedBox(width: 8),
            Text(amount,
                style: TextStyle(
                    fontSize: FontScale.caption,
                    fontWeight: FontWeight.w700,
                    color: context.picposText,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(width: 8),
            SizedBox(
              width: 34,
              child: Text(percent,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: FontScale.micro, color: context.picposMuted)),
            ),
          ],
        ),
      );
}
