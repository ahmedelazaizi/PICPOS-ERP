import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'figure_widgets.dart';
import 'report_data.dart';

/// «الشهر حتى اليوم»: `kpi.month` and `profit.month`, each figure with the
/// same figure of today (`kpi.today`, `profit.today`) under it.
class MonthSection extends StatelessWidget {
  const MonthSection({
    super.key,
    required this.t,
    required this.data,
    required this.scope,
  });
  final Tr t;
  final ReportData data;
  final String scope;

  String _basis(String basisKey, String periodKey) =>
      '${t(basisKey)} · ${t(periodKey)} · ${data.scopeLabel(scope, t)}';

  @override
  Widget build(BuildContext context) {
    final kpiMonth = data.payload(SnapshotKinds.kpiMonth, scope);
    final profitMonth = data.payload(SnapshotKinds.profitMonth, scope);
    final kpiToday = data.payload(SnapshotKinds.kpiToday, scope);
    final profitToday = data.payload(SnapshotKinds.profitToday, scope);

    List<Widget> figure(
      String label,
      String field,
      String basisKey,
      Map<Object?, Object?>? month,
      Map<Object?, Object?>? today,
    ) => [
      if (month != null && month[field] != null) ...[
        FigureLine(
          label: label,
          value: '${month[field]}',
          basis: _basis(basisKey, 'rpPeriodMonth'),
        ),
        if (today != null && today[field] != null)
          FigureLine(
            label: t('rpToday'),
            value: '${today[field]}',
            basis: _basis(basisKey, 'rpPeriodToday'),
            indent: true,
          ),
      ],
    ];

    return ReportBlock(
      title: t('rpMonthTitle'),
      subtitle: t('rpMonthSub'),
      unavailable: kpiMonth == null && profitMonth == null
          ? t('rpUnavailable')
          : null,
      children: [
        ...figure(t('rpNetSales'), 'netSales', 'rbNetSales', kpiMonth, kpiToday),
        ...figure(t('rpInvoices'), 'invoiceCount', 'rbInvoices', kpiMonth, kpiToday),
        ...figure(t('rpGross'), 'grossProfit', 'rbGross', profitMonth, profitToday),
        ...figure(t('rpReturns'), 'returns', 'rbReturns', kpiMonth, kpiToday),
        ...figure(t('rpNetProfit'), 'netProfit', 'rbNetProfit', profitMonth, profitToday),
      ],
    );
  }
}
