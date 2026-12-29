import 'package:flutter/material.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/reporting/kpi/dashboard_engine.dart';
import '../../../data/reporting/kpi/dashboard_model.dart';
import '../../../domain/reporting/reporting.dart';
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../grid/report_value_format.dart';

String _money(num value, int decimalPlaces) => picposSigned(
    ReportValueFormat(decimalPlaces: decimalPlaces).measure(
        ReportRegistry.standard.measure('net_sales')!, value));

String _two(int v) => v.toString().padLeft(2, '0');

/// لوح بعنوان يفتح تقريره.
class _Panel extends StatelessWidget {
  const _Panel({
    super.key,
    required this.title,
    required this.children,
    this.onOpen,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Material(
        color: context.picposCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: context.picposHairline),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                      fontSize: FontScale.body,
                      fontWeight: FontWeight.w800,
                      color: context.picposText),
                ),
                const SizedBox(height: 8),
                ...children,
              ],
            ),
          ),
        ),
      );
}

TextStyle _small(BuildContext context) => TextStyle(
      fontSize: FontScale.micro,
      height: 1.5,
      color: context.picposMuted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// أعمدة صافي المبيعات ومجمل الربح لكل فترة.
class DashboardTrendPanel extends StatelessWidget {
  const DashboardTrendPanel({
    super.key,
    required this.data,
    required this.onOpen,
  });

  final DashboardData data;
  final ValueChanged<String> onOpen;

  static const double _height = 120;

  @override
  Widget build(BuildContext context) {
    var top = 0.0;
    for (final p in data.trend) {
      for (final v in [p.netSales, p.grossProfit]) {
        if (v != null && v.abs() > top) top = v.abs().toDouble();
      }
    }
    return _Panel(
      key: const Key('dashboard_trend'),
      title: data.trendFromLedger
          ? tr('اتجاه المبيعات والأرباح · من الأستاذ')
          : tr('اتجاه المبيعات والأرباح'),
      onOpen: data.trend.isEmpty
          ? null
          : () => onOpen(data.trendFromLedger
              ? DashboardEngine.income
              : DashboardEngine.salesSummary),
      children: [
        if (data.trend.isEmpty)
          Text(tr('لا يتاح الاتجاه'), style: _small(context))
        else ...[
          Wrap(
            spacing: 12,
            children: [
              _legend(context, AppColors.primary, tr('صافي المبيعات')),
              _legend(context, AppColors.success, tr('مجمل الربح')),
              if (data.trend.any((p) =>
                  (p.netSales ?? 0) < 0 || (p.grossProfit ?? 0) < 0))
                _legend(context, AppColors.error, tr('سالب')),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, p) in data.trend.indexed)
                Expanded(
                  child: Column(
                    key: ValueKey('dashboard_trend_$i'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: _height,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            _bar(p.netSales, top, AppColors.primary),
                            const SizedBox(width: 3),
                            _bar(p.grossProfit, top, AppColors.success),
                          ],
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          p.netSales == null
                              ? '—'
                              : _money(p.netSales!, data.decimalPlaces),
                          style: _small(context),
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          p.grossProfit == null
                              ? '—'
                              : _money(p.grossProfit!, data.decimalPlaces),
                          style: _small(context)
                              .copyWith(color: AppColors.success),
                        ),
                      ),
                      Text(_periodLabel(p.period), style: _small(context)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  static Widget _legend(BuildContext context, Color color, String text) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 10, height: 10, color: color),
          const SizedBox(width: 4),
          Text(text, style: _small(context)),
        ],
      );

  static Widget _bar(num? value, double top, Color color) => Container(
        width: 14,
        height: value == null || top == 0 ? 0 : _height * value.abs() / top,
        color: (value ?? 0) < 0 ? AppColors.error : color,
      );

  /// الشهر وحده لشهر تقويمي، وإلا أول الفترة.
  String _periodLabel(ReportPeriod p) {
    final monthly = data.period.from.day == 1 &&
        data.period.from.month == data.period.to.month &&
        data.period.from.year == data.period.to.year;
    return monthly
        ? '${_two(p.from.month)}-${p.from.year}'
        : '${_two(p.from.day)}-${_two(p.from.month)}';
  }
}

/// توزيع صافي المبيعات على الفروع، ومجموعها يساوي إجمالي تقريره.
class DashboardBranchPanel extends StatelessWidget {
  const DashboardBranchPanel({
    super.key,
    required this.data,
    required this.onOpen,
  });

  final DashboardData data;
  final ValueChanged<String> onOpen;

  static const int _shown = 7;

  @override
  Widget build(BuildContext context) {
    final rows = data.branches;
    final top = rows.fold<num>(
        0, (m, r) => r.netSales.abs() > m ? r.netSales.abs() : m);
    // ما بعد أكبر الفروع يُجمع، فيبقى المجموع ظاهراً كاملاً.
    final shown = rows.length > _shown ? rows.take(_shown - 1).toList() : rows;
    final rest = rows.skip(shown.length).fold<num>(0, (s, r) => s + r.netSales);
    Widget line(String name, num value) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _small(context)),
                  ),
                  Text(_money(value, data.decimalPlaces),
                      style: _small(context)),
                ],
              ),
              LinearProgressIndicator(
                value: top == 0 ? 0 : (value.abs() / top).clamp(0, 1).toDouble(),
                color: value < 0 ? AppColors.error : AppColors.primary,
                backgroundColor: context.picposHairline,
                minHeight: 6,
              ),
            ],
          ),
        );
    final ready = data.branchesStatus == DashboardStatus.ready;
    return _Panel(
      key: const Key('dashboard_branches'),
      title: tr('توزيع المبيعات حسب الفرع · من المستندات'),
      onOpen: ready ? () => onOpen(DashboardEngine.byBranch) : null,
      children: [
        if (!ready)
          Text(
              data.branchesStatus == DashboardStatus.denied
                  ? tr('بلا صلاحية')
                  : tr('تعذر التحميل'),
              style: _small(context))
        else if (rows.isEmpty)
          Text(tr('لا مبيعات في الفترة'), style: _small(context))
        else ...[
          for (final r in shown) line(r.name ?? tr('بلا فرع'), r.netSales),
          if (shown.length < rows.length) line(tr('أخرى'), rest),
          Text(
            '${tr('الإجمالي')}: '
            '${_money(data.branchesTotal ?? 0, data.decimalPlaces)}',
            key: const Key('dashboard_branches_total'),
            style: _small(context).copyWith(fontWeight: FontWeight.w800),
          ),
        ],
      ],
    );
  }
}

class DashboardAlertPanel extends StatelessWidget {
  const DashboardAlertPanel({
    required this.panelKey,
    required this.title,
    required this.countText,
    required this.alert,
    required this.decimalPlaces,
    required this.money,
    required this.onOpen,
  }) : super(key: panelKey);

  final Key panelKey;
  final String title;
  final String countText;
  final DashboardAlert alert;
  final int decimalPlaces;

  /// القيم مبالغ، وإلا كميات ناقصة.
  final bool money;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final ready = alert.status == DashboardStatus.ready;
    final quantity = ReportRegistry.standard.measure('shortage_quantity')!;
    String text(num v) => money
        ? _money(v, decimalPlaces)
        : ReportValueFormat(decimalPlaces: decimalPlaces).measure(quantity, v);
    return _Panel(
      title: title,
      onOpen: ready ? () => onOpen(alert.reportId) : null,
      children: [
        if (!ready)
          Text(
              alert.status == DashboardStatus.denied
                  ? tr('بلا صلاحية')
                  : tr('تعذر التحميل'),
              style: _small(context))
        else ...[
          Text(
            alert.total == null
                ? countText
                : '$countText · ${_money(alert.total!, decimalPlaces)}',
            style: _small(context).copyWith(fontWeight: FontWeight.w800),
          ),
          for (final row in alert.rows)
            Row(
              children: [
                Expanded(
                  child: Text(row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _small(context)),
                ),
                Text(text(row.value), style: _small(context)),
              ],
            ),
        ],
      ],
    );
  }
}
