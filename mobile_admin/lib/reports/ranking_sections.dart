import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'figure_widgets.dart';
import 'report_data.dart';

/// «أداء الفروع»: `branches.performance` (scope `all`), highest sales first.
class BranchesSection extends StatelessWidget {
  const BranchesSection({super.key, required this.t, required this.data});
  final Tr t;
  final ReportData data;

  String _name(Map row) => '${row['name'] ?? t('rpBranchN', {'n': row['branchId']})}';

  @override
  Widget build(BuildContext context) {
    final rows = data.payload(SnapshotKinds.branches, kScopeAll)?['rows'];
    final list = rows is List ? rows.whereType<Map>().toList() : null;
    list?.sort(
      (a, b) =>
          ReportData.number(b['sales']).compareTo(ReportData.number(a['sales'])),
    );
    return ReportBlock(
      title: t('rpBranchesTitle'),
      subtitle: t('rpBranchesSub'),
      unavailable: list == null ? t('rpUnavailable') : null,
      children: [
        if (list != null && list.isEmpty) Text(t('rpNoRows')),
        for (final row in list ?? const <Map>[])
          FigureLine(
            key: ValueKey('branch.${row['branchId']}'),
            label: _name(row),
            value: '${row['sales']}',
            basis:
                '${t('rpInvoiceCount', {'n': row['invoiceCount'] ?? 0})} · '
                '${t('rbBranchSales')} · ${t('rpPeriodMonth')} · ${_name(row)}',
          ),
      ],
    );
  }
}

/// «المناديب»: `reps.performance` (scope `all`): sales, returns, collections.
class RepsSection extends StatelessWidget {
  const RepsSection({super.key, required this.t, required this.data});
  final Tr t;
  final ReportData data;

  String _basis(String basisKey) =>
      '${t(basisKey)} · ${t('rpPeriodMonth')} · ${t('rpAllBranches')}';

  @override
  Widget build(BuildContext context) {
    final rows = data.payload(SnapshotKinds.reps, kScopeAll)?['rows'];
    final list = rows is List ? rows.whereType<Map>().toList() : null;
    return ReportBlock(
      title: t('rpRepsTitle'),
      subtitle: t('rpRepsSub'),
      unavailable: list == null ? t('rpUnavailable') : null,
      children: [
        if (list != null && list.isEmpty) Text(t('rpNoRows')),
        for (final (i, row) in (list ?? const <Map>[]).indexed) ...[
          if (i > 0) const Divider(),
          Text(
            '${row['name'] ?? ''}',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          FigureLine(
            label: t('rpSales'),
            value: '${row['sales']}',
            basis:
                '${t('rpInvoiceCount', {'n': row['invoiceCount'] ?? 0})} · '
                '${_basis('rbRepSales')}',
          ),
          FigureLine(
            label: t('rpReturns'),
            value: '${row['returns']}',
            basis: _basis('rbRepReturns'),
          ),
          FigureLine(
            label: t('rpCollections'),
            value: '${row['collections']}',
            basis: _basis('rbRepCollections'),
          ),
        ],
      ],
    );
  }
}
