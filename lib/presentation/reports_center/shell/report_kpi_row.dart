import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_value_format.dart';

/// مؤشرات التقرير فوق الجدول، كما أعادها المحرك من كامل النتائج.
///
/// الأول هو رقم التقرير الرئيسي فيُبرز. ومؤشر حجبه المحرك لا بطاقة له.
class ReportKpiRow extends StatelessWidget {
  const ReportKpiRow({
    super.key,
    required this.registry,
    required this.definition,
    required this.result,
  });

  final ReportRegistry registry;
  final ReportDefinition definition;
  final ReportResult result;

  static const double _gap = 8;
  static const double _minCard = 128;

  @override
  Widget build(BuildContext context) {
    final measures = [
      for (final id in definition.kpis)
        if (result.kpis.containsKey(id)) registry.measure(id)!,
    ];
    if (measures.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final perRow = ((constraints.maxWidth + _gap) / (_minCard + _gap))
            .floor()
            .clamp(1, measures.length);
        final width =
            (constraints.maxWidth - _gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final (i, m) in measures.indexed)
              SizedBox(
                width: width,
                child: _KpiCard(measure: m, result: result, primary: i == 0),
              ),
          ],
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.measure,
    required this.result,
    required this.primary,
  });

  final ReportMeasure measure;
  final ReportResult result;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final value = result.kpis[measure.id];
    final ink = primary ? AppColors.textOnDark : context.picposText;
    final quiet = primary
        ? AppColors.textOnDark.withValues(alpha: .82)
        : context.picposMuted;
    final small = TextStyle(
      fontSize: FontScale.micro,
      height: 16 / 11,
      fontWeight: FontWeight.w700,
      color: quiet,
    );
    final change = _change(value);
    return Material(
      key: ValueKey('report_kpi_${measure.id}'),
      color: primary ? AppColors.primaryDark : context.picposCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: context.picposHairline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(measure.label(),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
            // مبلغ كبير يصغر خطه ولا تُقص خاناته.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(
                  text: value == null
                      ? reportNotCalculable
                      : picposSigned(
                          ReportValueFormat(decimalPlaces: result.decimalPlaces)
                              .measure(measure, value)),
                  children: [
                    if (value != null && measure.type == ReportValueType.money)
                      TextSpan(text: ' ${result.currencyCode}', style: small),
                  ],
                ),
                maxLines: 1,
                style: TextStyle(
                  fontSize: value == null ? FontScale.body : FontScale.metric,
                  height: 1.4,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (change != null)
              Text(change,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: small),
          ],
        ),
      ),
    );
  }

  /// التغير عن الفترة المرجعية، بلا لون: ارتفاع المرتجعات ليس كارتفاع البيع.
  String? _change(num? value) {
    final reference = result.referenceKpis;
    if (reference == null || value == null) return null;
    final before = reference[measure.id];
    if (before == null) return reportNotCalculable;
    // الكميات والمعدلات تحمل كسوراً، والنسبة لا تتغير بضرب الطرفين.
    int whole(num v) => measure.type == ReportValueType.quantity ||
            measure.type == ReportValueType.times
        ? (v * 1000000).round()
        : v.toInt();
    final change = ReportChange(reference: whole(before), current: whole(value));
    final arrow = change.basisPoints == null || change.difference == 0
        ? ''
        : change.difference > 0
            ? '▲ '
            : '▼ ';
    return '$arrow${picposSigned(change.text)}';
  }
}
