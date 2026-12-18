import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import 'admin_header.dart';
import 'dashboard_parts.dart';

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.session});
  final AdminSession session;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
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
    final today = snapshots?.find(SnapshotKinds.kpiToday);
    final figures = today?.payload is Map ? today!.payload as Map : const {};
    // Gross profit is guarded by `dashboard_profit`, so it travels only in
    // `profit.today`. Without that snapshot (no permission, or an older
    // office) the card shows «—»; a stale `grossProfit` in `kpi.today` from an
    // older office is never shown.
    final profit = snapshots?.find(SnapshotKinds.profitToday);
    final profitFigures = profit?.payload is Map
        ? profit!.payload as Map
        : const {};
    final cash = snapshots?.find(SnapshotKinds.cash);
    final accounts = cash?.payload is Map
        ? (cash!.payload as Map)['accounts'] as List?
        : null;
    final stale =
        today != null &&
        DateTime.now().isAfter(today.asOf.add(const Duration(minutes: 15)));
    final phone = MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium;
    final edge = phone ? PicPosSpacing.md : PicPosSpacing.gutter;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.picposMuted,
    );
    final kpis = <DashboardKpi>[
      (
        label: t('kpiNetSales'),
        value: figures['netSales']?.toString() ?? '—',
        icon: Icons.payments_outlined,
        tone: PicPosTone.brand,
        footnote: session.paired ? null : t('kpiAfterPairing'),
      ),
      (
        label: t('kpiInvoices'),
        value: figures['invoiceCount']?.toString() ?? '—',
        icon: Icons.receipt_outlined,
        tone: PicPosTone.brand,
        footnote: session.paired ? null : t('kpiAfterPairing'),
      ),
      (
        label: t('kpiGrossProfit'),
        value: profitFigures['grossProfit']?.toString() ?? '—',
        icon: Icons.trending_up,
        tone: PicPosTone.success,
        footnote: session.paired ? null : t('kpiAfterPairing'),
      ),
      (
        label: t('kpiReturns'),
        value: figures['returns']?.toString() ?? '—',
        icon: Icons.assignment_return_outlined,
        tone: PicPosTone.warning,
        footnote: session.paired ? null : t('kpiAfterPairing'),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminHeader(
          title: t('navDashboard'),
          subtitle: t('dashboardSub'),
          icon: Icons.space_dashboard_outlined,
          status: today != null
              ? AsOfBadge(asOf: today.asOf, now: DateTime.now())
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
              if (today != null) ...[
                Text('${t('asOf')}: ${today.asOf.toLocal()}', style: muted),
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
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (session.loggedIn && (snapshots?.items.isEmpty ?? true))
                Padding(
                  padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
                  child: Text(t('noVerifiedData')),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
                  child: Text('${t('requestFailed')}: ${S.errorText(context, _error!)}'),
                ),
              DashboardKpiGrid(kpis: kpis),
              const SizedBox(height: PicPosSpacing.lg),
              PicPosBlock(
                title: t('cashBanks'),
                subtitle: t('cashBanksSub'),
                child: accounts == null
                    ? InlineEmptyState(
                        icon: session.paired ? PicPosIcons.sync : Icons.link_off,
                        title: session.paired
                            ? t('noVerifiedData')
                            : t('notPaired'),
                        message: session.paired ? null : t('notPairedMsg'),
                      )
                    : Column(
                        children: [
                          for (final account in accounts)
                            CashAccountRow(
                              name: '${account['name']}',
                              balance: '${account['balance']}',
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
