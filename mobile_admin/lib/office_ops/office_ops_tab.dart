import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import '../operations/operations_format.dart';
import '../reports/report_data.dart';
import 'office_ops_data.dart';
import 'office_ops_tile.dart';

/// «المكتب» inside «النشاط»: the signed `ops.recent` rows of the chosen scope,
/// grouped by local day, newest first. Read only from the snapshots the phone
/// holds; every item is verified again before a row is drawn.
class OfficeOpsTab extends StatefulWidget {
  const OfficeOpsTab({super.key, required this.session});
  final AdminSession session;

  @override
  State<OfficeOpsTab> createState() => _OfficeOpsTabState();
}

class _OfficeOpsTabState extends State<OfficeOpsTab> {
  OfficeOpsData _data = OfficeOpsData.empty;
  VerifiedSnapshots? _source;
  String? _scope;
  OfficeOpsFilter _filter = OfficeOpsFilter.all;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_sync);
    _sync();
  }

  @override
  void dispose() {
    widget.session.removeListener(_sync);
    super.dispose();
  }

  void _sync() {
    final src = widget.session.snapshots;
    if (identical(src, _source) && _source != null) return;
    _source = src;
    unawaited(() async {
      final data = await verifyOfficeOps(src, widget.session.verifier);
      if (mounted && identical(src, _source)) setState(() => _data = data);
    }());
  }

  String _filterLabel(Tr t, OfficeOpsFilter f) => t(switch (f) {
    OfficeOpsFilter.all => 'ofFilterAll',
    OfficeOpsFilter.sales => 'ofFilterSales',
    OfficeOpsFilter.returns => 'ofFilterReturns',
    OfficeOpsFilter.shifts => 'ofFilterShifts',
    OfficeOpsFilter.other => 'ofFilterOther',
  });

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final snapshots = widget.session.snapshots;
    final report = ReportData(snapshots);
    // Report scopes (the same picker as «التقارير») plus any scope an ops
    // snapshot reached; «all» only when some snapshot of scope all arrived.
    final scopes = {...report.scopes, ..._data.byScope.keys}.toList()
      ..sort((a, b) {
        if (a == kScopeAll) return -1;
        if (b == kScopeAll) return 1;
        return (ReportData.branchIdOf(a) ?? 0).compareTo(ReportData.branchIdOf(b) ?? 0);
      });
    final scope = scopes.contains(_scope) ? _scope! : (scopes.isEmpty ? null : scopes.first);
    final entry = scope == null ? null : _data.byScope[scope];
    final now = DateTime.now();
    final phone = MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium;
    final edge = phone ? PicPosSpacing.md : PicPosSpacing.gutter;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: context.picposMuted);
    final widgets = <Widget>[];
    if (entry != null) {
      DateTime? day;
      for (final r in entry.rows(_filter)) {
        final l = r.at.toLocal();
        if (day == null || day.year != l.year || day.month != l.month || day.day != l.day) {
          day = l;
          widgets.add(
            Padding(
              key: Key('office.day.${l.year}-${l.month}-${l.day}'),
              padding: const EdgeInsets.only(top: PicPosSpacing.md),
              child: Text(dayHeading(t, r.at, now), style: Theme.of(context).textTheme.titleSmall),
            ),
          );
        }
        widgets.add(OfficeOpTile(row: r));
      }
    }
    final unverified = _data.unverified > 0 || (snapshots?.rejected ?? 0) > 0;
    return ListView(
      key: const Key('office.list'),
      padding: EdgeInsets.all(edge),
      children: [
        Text(t('ofHeading'), style: Theme.of(context).textTheme.titleSmall),
        if (entry != null) ...[
          const SizedBox(height: PicPosSpacing.xs),
          Wrap(
            spacing: PicPosSpacing.sm,
            runSpacing: PicPosSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AsOfBadge(asOf: entry.item.asOf, now: now),
              if (ReportData.isStale(entry.item, now))
                StatusPill(label: t('staleSnapshot'), tone: PicPosTone.warning),
            ],
          ),
          Text('${t('rpUpdated')}: ${stampText(entry.item.asOf)}', style: muted),
        ],
        if (unverified)
          Padding(
            padding: const EdgeInsets.only(top: PicPosSpacing.sm),
            child: Text(
              t('ofUnverified'),
              key: const Key('office.unverified'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (scopes.length > 1 || (scope != null && scope != kScopeAll)) ...[
          const SizedBox(height: PicPosSpacing.sm),
          Wrap(
            spacing: PicPosSpacing.sm,
            runSpacing: PicPosSpacing.xs,
            children: [
              for (final s in scopes)
                ChoiceChip(
                  key: Key('office.scope.$s'),
                  label: Text(report.scopeLabel(s, t)),
                  selected: s == scope,
                  onSelected: (_) => setState(() => _scope = s),
                ),
            ],
          ),
        ],
        if (entry == null)
          Padding(
            padding: const EdgeInsets.all(PicPosSpacing.lg),
            child: Text(
              t('ofNotYet'),
              key: const Key('office.notYet'),
              textAlign: TextAlign.center,
              style: muted,
            ),
          )
        else ...[
          const SizedBox(height: PicPosSpacing.sm),
          Wrap(
            spacing: PicPosSpacing.sm,
            runSpacing: PicPosSpacing.xs,
            children: [
              for (final f in OfficeOpsFilter.values)
                ChoiceChip(
                  key: Key('office.filter.${f.name}'),
                  label: Text(_filterLabel(t, f)),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
            ],
          ),
          if (widgets.isEmpty)
            Padding(
              padding: const EdgeInsets.all(PicPosSpacing.lg),
              child: Text(t('ofEmpty'), textAlign: TextAlign.center, style: muted),
            ),
          ...widgets,
          if (entry.payload.skipped > 0)
            Padding(
              padding: const EdgeInsets.only(top: PicPosSpacing.sm),
              child: Text(
                t('ofSkipped', {'n': entry.payload.skipped}),
                key: const Key('office.skipped'),
                style: muted,
              ),
            ),
        ],
      ],
    );
  }
}
