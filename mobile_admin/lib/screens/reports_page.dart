import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import '../reports/month_section.dart';
import '../reports/parties_section.dart';
import '../reports/ranking_sections.dart';
import '../reports/report_data.dart';
import '../reports/sales_trend.dart';
import 'admin_header.dart';
import 'dashboard_parts.dart';

/// «التقارير»: month-to-date, branches, reps and balances, read only from the
/// signed snapshots the phone already holds (no request of its own besides
/// the refresh button).
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.session});
  final AdminSession session;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String? _scope;
  String? _error;

  Future<void> _refresh() async {
    try {
      await widget.session.refresh();
      if (mounted) setState(() => _error = null);
    } on ApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    } on Exception {
      if (mounted) setState(() => _error = 'unknown_error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final session = widget.session;
    final snapshots = session.snapshots;
    final data = ReportData(snapshots);
    final scopes = data.scopes;
    final scope = scopes.contains(_scope)
        ? _scope!
        : (scopes.isEmpty ? null : scopes.first);
    final anchor = scope == null ? null : data.anchor(scope);
    final now = DateTime.now();
    final stale = ReportData.isStale(anchor, now);
    final phone = MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium;
    final edge = phone ? PicPosSpacing.md : PicPosSpacing.gutter;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.picposMuted,
    );
    // The company-wide tables exist only in scope `all`; a user limited to
    // branches sees their sections say so instead of a branch table.
    final wide = scope == null || scope == kScopeAll || !data.hasAll;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminHeader(
          title: t('navReports'),
          subtitle: t('reportsSub'),
          icon: Icons.analytics_outlined,
          status: anchor != null
              ? AsOfBadge(asOf: anchor.asOf, now: now)
              : session.loggedIn
              ? null
              : StatusPill(
                  label: t('dashStatusOffline'),
                  tone: PicPosTone.warning,
                  icon: PicPosIcons.offline,
                ),
          showRefresh: true,
          onRefresh: session.loggedIn ? _refresh : null,
          refreshLabel: t('refresh'),
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.all(edge),
            children: [
              if (anchor != null) ...[
                Text('${t('rpUpdated')}: ${anchor.asOf.toLocal()}', style: muted),
                if (stale)
                  Padding(
                    padding: const EdgeInsets.only(top: PicPosSpacing.xs),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: StatusPill(
                        label: t('staleSnapshot'),
                        tone: PicPosTone.warning,
                      ),
                    ),
                  ),
                const SizedBox(height: PicPosSpacing.sm),
              ],
              if (snapshots != null && snapshots.rejected > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
                  child: Text(
                    t('unverifiedSnapshots'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
                  child: Text('${t('requestFailed')}: ${S.errorText(context, _error!)}'),
                ),
              if (scope == null)
                InlineEmptyState(
                  icon: session.paired ? PicPosIcons.sync : Icons.link_off,
                  title: session.paired ? t('rpNoScope') : t('notPaired'),
                  message: session.paired ? t('noVerifiedData') : t('notPairedMsg'),
                )
              else ...[
                Text(t('rpPickScope'), style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: PicPosSpacing.xs),
                Wrap(
                  spacing: PicPosSpacing.sm,
                  runSpacing: PicPosSpacing.xs,
                  children: [
                    for (final s in scopes)
                      ChoiceChip(
                        key: Key('reports.scope.$s'),
                        label: Text(data.scopeLabel(s, t)),
                        selected: s == scope,
                        onSelected: (_) => setState(() => _scope = s),
                      ),
                  ],
                ),
                const SizedBox(height: PicPosSpacing.md),
                MonthSection(t: t, data: data, scope: scope),
                const SizedBox(height: PicPosSpacing.lg),
                if (wide) ...[
                  BranchesSection(t: t, data: data),
                  const SizedBox(height: PicPosSpacing.lg),
                  RepsSection(t: t, data: data),
                  const SizedBox(height: PicPosSpacing.lg),
                ],
                PartiesSection(t: t, data: data, scope: scope),
                SalesTrendSection(
                  key: ValueKey('trend.$scope'),
                  session: session,
                  scope: scope,
                  t: t,
                  data: data,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
