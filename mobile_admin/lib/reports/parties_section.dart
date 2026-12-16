import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'figure_widgets.dart';
import 'report_data.dart';

/// «الذمم»: `parties.position` of the chosen scope: what customers owe
/// (`receivables`), what is owed to suppliers (`payables`), each with its
/// four ageing bands and the top 20 parties.
class PartiesSection extends StatelessWidget {
  const PartiesSection({
    super.key,
    required this.t,
    required this.data,
    required this.scope,
  });
  final Tr t;
  final ReportData data;
  final String scope;

  static const _bands = ['rpAge0', 'rpAge1', 'rpAge2', 'rpAge3'];

  String _basis(String basisKey) =>
      '${t(basisKey)} · ${t('rpPeriodAsOf')} · ${data.scopeLabel(scope, t)}';

  List<Widget> _side(
    BuildContext context,
    String titleKey,
    Object? raw,
    String id,
  ) {
    if (raw is! Map) return const [];
    final aging = raw['aging'] is List ? raw['aging'] as List : const [];
    final top = raw['top'] is List
        ? (raw['top'] as List).whereType<Map>().toList()
        : <Map>[];
    return [
      Text(t(titleKey), style: const TextStyle(fontWeight: FontWeight.w800)),
      FigureLine(
        key: ValueKey('parties.$id.total'),
        label: t('rpTotal'),
        value: '${raw['total']}',
        basis: _basis('rbBalance'),
      ),
      for (var i = 0; i < _bands.length && i < aging.length; i++)
        FigureLine(
          key: ValueKey('parties.$id.age$i'),
          label: t(_bands[i]),
          value: '${aging[i]}',
          basis: _basis('rbAging'),
          indent: true,
        ),
      if (top.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: PicPosSpacing.sm),
          child: Text(
            t('rpTop'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      for (final row in top)
        FigureLine(
          label: '${row['name'] ?? ''}',
          value: '${row['balance']}',
          basis: _basis('rbBalance'),
          indent: true,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = data.payload(SnapshotKinds.parties, scope);
    return ReportBlock(
      title: t('rpPartiesTitle'),
      subtitle: t('rpPartiesSub'),
      unavailable: p == null ? t('rpUnavailable') : null,
      children: [
        ..._side(context, 'rpReceivables', p?['receivables'], 'receivables'),
        const SizedBox(height: PicPosSpacing.md),
        ..._side(context, 'rpPayables', p?['payables'], 'payables'),
      ],
    );
  }
}
