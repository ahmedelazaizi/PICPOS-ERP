import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import '../screens/approvals_page.dart';
import '../screens/dashboard_page.dart';
import '../screens/placeholder_page.dart';
import '../screens/settings_page.dart';

/// M-A screen map (ARCHITECTURE-M §3.1): bottom bar on phones (Notifications
/// and Settings under «المزيد»), navigation rail with all six on tablets.
class AdminShell extends StatefulWidget {
  const AdminShell({
    super.key,
    required this.session,
    this.initialIndex = 0,
    required this.onOpenPairing,
  });
  final int initialIndex;
  final AdminSession session;
  final VoidCallback onOpenPairing;

  /// Number of destinations in the full map (visible or not). A destination
  /// index (`initialIndex`, deep links) always refers to this map; a hidden
  /// placeholder falls back to the dashboard.
  static const destinationCount = 6;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

/// Owner decision (first delivery): the three tabs that only show
/// «قيد الإنشاء» (Reports, Operations, Notifications) stay out of the bottom
/// bar and the rail. Flip this one constant to bring them back.
const bool kShowPlaceholderTabs = false;

class _Entry {
  const _Entry(this.destination, this.page, {this.placeholder = false});
  final PicPosDestination destination;
  final Widget Function() page;
  final bool placeholder;
}

class _AdminShellState extends State<AdminShell> {
  /// Position in the full six-destination map.
  late int _index = widget.initialIndex;

  List<_Entry> _entries(Tr t) => [
    _Entry(
      PicPosDestination(
        icon: Icons.space_dashboard_outlined,
        selectedIcon: Icons.space_dashboard,
        label: t('navDashboard'),
      ),
      () => DashboardPage(session: widget.session),
    ),
    _Entry(
      PicPosDestination(
        icon: Icons.fact_check_outlined,
        selectedIcon: Icons.fact_check,
        label: t('navApprovals'),
      ),
      () => ApprovalsPage(session: widget.session),
    ),
    _Entry(
      PicPosDestination(
        icon: Icons.analytics_outlined,
        selectedIcon: Icons.analytics,
        label: t('navReports'),
      ),
      () => PlaceholderPage(
        title: t('navReports'),
        subtitle: t('reportsSub'),
        icon: Icons.analytics_outlined,
        message: t('reportsComing'),
      ),
      placeholder: true,
    ),
    _Entry(
      PicPosDestination(
        icon: Icons.receipt_long_outlined,
        selectedIcon: Icons.receipt_long,
        label: t('navOperations'),
      ),
      () => PlaceholderPage(
        title: t('navOperations'),
        subtitle: t('operationsSub'),
        icon: Icons.receipt_long_outlined,
        message: t('operationsComing'),
      ),
      placeholder: true,
    ),
    _Entry(
      PicPosDestination(
        icon: Icons.notifications_outlined,
        selectedIcon: Icons.notifications,
        label: t('navNotifications'),
      ),
      () => PlaceholderPage(
        title: t('navNotifications'),
        subtitle: t('notificationsSub'),
        icon: Icons.notifications_outlined,
        message: t('notificationsComing'),
      ),
      placeholder: true,
    ),
    _Entry(
      PicPosDestination(
        icon: Icons.settings_outlined,
        selectedIcon: Icons.settings,
        label: t('navSettings'),
      ),
      () => SettingsPage(
        session: widget.session,
        onOpenPairing: widget.onOpenPairing,
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final all = _entries(t);
    // Full-map indexes of the destinations that are shown.
    final shown = [
      for (var i = 0; i < all.length; i++)
        if (kShowPlaceholderTabs || !all[i].placeholder) i,
    ];
    var current = _index;
    if (!shown.contains(current)) current = 0;
    // On a phone the last tab stays «المزيد» (it holds Settings), as before the
    // placeholders were hidden; the rail keeps the plain «الإعدادات».
    final phone = MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium;
    final moreLabel = Tr.of(context, picposUiStrings)('more');
    return PicPosAdaptiveScaffold(
      selectedIndex: shown.indexOf(current),
      onSelected: (i) => setState(() => _index = shown[i]),
      railLeading: const _Wordmark(),
      destinations: [
        for (final i in shown)
          if (phone && i == AdminShell.destinationCount - 1)
            PicPosDestination(
              icon: Icons.more_horiz,
              label: moreLabel,
            )
          else
            all[i].destination,
      ],
      body: all[current].page(),
    );
  }
}
class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.md),
      child: Text(
        'PicPos',
        textDirection: TextDirection.ltr,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: context.picposBrandInk,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}
