import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/edition/edition_features.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/reporting/kpi/dashboard_model.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_value_format.dart';

/// المؤشرات الثمانية، أربعة في الصف ما اتسع العرض.
class DashboardCards extends StatelessWidget {
  const DashboardCards({
    super.key,
    required this.data,
    required this.registry,
    required this.onOpen,
  });

  final DashboardData data;
  final ReportRegistry registry;
  final ValueChanged<String> onOpen;

  static const double _gap = 8;
  static const double _minCard = 240;

  static String label(DashboardMetric metric) => switch (metric) {
        DashboardMetric.netSales => tr('صافي المبيعات'),
        DashboardMetric.grossProfit => tr('مجمل الربح'),
        DashboardMetric.operatingExpenses => tr('المصروفات التشغيلية'),
        DashboardMetric.netProfit => tr('صافي الربح'),
        DashboardMetric.receivables => tr('ذمم العملاء'),
        DashboardMetric.payables => tr('ذمم الموردين'),
        DashboardMetric.inventoryValue => tr('قيمة المخزون'),
        DashboardMetric.liquidity => tr('السيولة النقدية'),
      };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final perRow = ((constraints.maxWidth + _gap) / (_minCard + _gap))
              .floor()
              .clamp(1, 4);
          final rows = [
            for (var i = 0; i < data.cards.length; i += perRow)
              data.cards.skip(i).take(perRow).toList(),
          ];
          return Column(
            children: [
              for (final row in rows) ...[
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < perRow; i++) ...[
                        if (i > 0) const SizedBox(width: _gap),
                        Expanded(
                          child: i < row.length
                              ? _card(context, row[i])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: _gap),
              ],
            ],
          );
        },
      );

  Widget _card(BuildContext context, DashboardCard card) {
    final format = ReportValueFormat(decimalPlaces: data.decimalPlaces);
    String money(num value) => picposSigned(
        format.measure(registry.measure(card.measureId)!, value));
    final small = TextStyle(
      fontSize: FontScale.micro,
      height: 1.5,
      fontWeight: FontWeight.w700,
      color: context.picposMuted,
    );
    final value = card.value;
    final text = switch (card.status) {
      DashboardStatus.ready => money(value!),
      DashboardStatus.denied => tr('بلا صلاحية'),
      DashboardStatus.failed => tr('تعذر التحميل'),
    };
    final ready = card.status == DashboardStatus.ready;
    return Material(
      key: ValueKey('dashboard_card_${card.metric.name}'),
      color: context.picposCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: context.picposHairline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: ready ? () => onOpen(card.reportId) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                card.fromLedger && editionAllows(EditionFeature.ledgerReconciliation)
                    ? '${label(card.metric)} · ${tr('من الأستاذ')}'
                    : label(card.metric),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: small,
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(
                  TextSpan(
                    text: text,
                    children: [
                      if (ready)
                        TextSpan(text: ' ${data.currencyCode}', style: small),
                    ],
                  ),
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: ready ? FontScale.metric : FontScale.body,
                    height: 1.5,
                    fontWeight: FontWeight.w800,
                    color: context.picposText,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (ready) ...[
                if (_change(card) case final change?)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (change.$1 case final up?) ...[
                        Icon(
                          up
                              ? PhosphorIconsBold.trendUp
                              : PhosphorIconsBold.trendDown,
                          key: ValueKey(
                              'dashboard_${up ? 'up' : 'down'}_${card.metric.name}'),
                          size: IconScale.compact,
                          color: context.picposMuted,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(child: Text(change.$2, style: small)),
                    ],
                  ),
                if (card.advance case final advance? when advance != 0)
                  Text('${tr('دفعات مقدمة')}: ${money(advance)}',
                      style: small),
                if (_match(card, money) case (final line, final differs))
                  Text(
                    line,
                    maxLines: 2,
                    style: differs
                        ? small.copyWith(color: AppColors.warning)
                        : small,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// اتجاه التغير (`null` بلا اتجاه) ونصه. بلا لون: ارتفاع المصروف ليس كارتفاع
  /// البيع.
  static (bool?, String)? _change(DashboardCard card) {
    final value = card.value, previous = card.previous;
    if (value == null || previous == null) return null;
    final change =
        ReportChange(reference: previous.toInt(), current: value.toInt());
    return (
      change.basisPoints == null || change.difference == 0
          ? null
          : change.difference > 0,
      '${picposSigned(change.text)} ${tr('عن الفترة السابقة')}',
    );
  }

  /// سطر المطابقة: الطرف الآخر وفرقه، ولا يُخفى الفرق.
  static (String, bool)? _match(
    DashboardCard card,
    String Function(num) money,
  ) {
    final documents = card.documentValue, ledger = card.ledgerValue;
    if (documents == null || ledger == null) return null;
    final difference = ledger - documents;
    if (difference == 0) {
      return (
        card.fromLedger ? tr('مطابق للمستندات') : tr('مطابق للأستاذ'),
        false,
      );
    }
    final other = card.fromLedger ? documents : ledger;
    final side = card.fromLedger ? tr('من المستندات') : tr('من الأستاذ');
    return (
      '$side: ${money(other)} · ${tr('الفرق')} ${money(difference)}',
      true,
    );
  }
}
