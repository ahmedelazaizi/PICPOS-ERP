import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import '../screens/approvals_page.dart';
import '../screens/dashboard_page.dart';
import '../screens/notifications_page.dart';
import '../screens/placeholder_page.dart';
import '../screens/reports_page.dart';
import '../screens/settings_page.dart';

/// M-A screen map (ARCHITECTURE-M §3.1): bottom bar on phones (Settings under
/// «المزيد»), navigation rail with every shown destination on tablets.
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
  /// tab falls back to the dashboard.
  static const destinationCount = 6;

  @override
  State<AdminShell> createState() => _AdminShellState();
}

/// Tabs kept out of the bottom bar and the rail, by id. «Reports» and
/// «Notifications» are real tabs now; «Operations» still waits for a cloud
/// batch (a read of the commands log), so it stays hidden. Remove an id from
/// this set to show that tab; every tab is decided on its own.
const Set<String> kHiddenTabs = {'operations'};

/// How often the open app re-reads the signed snapshots so the notification
/// badge stays current while another tab is in front.
const kNotificationsPoll = Duration(seconds: 60);

class _Entry {
  const _Entry(this.id, this.destination, this.page);
  final String id;
  final PicPosDestination destination;
  final Widget Function() page;
  bool get hidden => kHiddenTabs.contains(id);
}

class _AdminShellState extends State<AdminShell> with WidgetsBindingObserver {
  /// Position in the full six-destination map.
  late int _index = widget.initialIndex;
  Timer? _poll;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startPoll();
    unawaited(widget.session.notifications.load().catchError((Object _) {}));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  void _startPoll() {
    _poll ??= Timer.periodic(kNotificationsPoll, (_) => unawaited(_reread()));
  }

  /// Nothing is read while the app is in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPoll();
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  Future<void> _reread() async {
    final session = widget.session;
    if (_polling || !mounted || !session.loggedIn || session.verifier == null) {
      return;
    }
    _polling = true;
    try {
      await session.refresh();
    } on Object {
      // the next tick tries again
    } finally {
      _polling = false;
    }
  }

  List<_Entry> _entries(Tr t, int unread) => [
    _Entry(
      'dashboard',
      PicPosDestination(
        icon: Icons.space_dashboard_outlined,
        selectedIcon: Icons.space_dashboard,
        label: t('navDashboard'),
      ),
      () => DashboardPage(session: widget.session),
    ),
    _Entry(
      'approvals',
      PicPosDestination(
        icon: Icons.fact_check_outlined,
        selectedIcon: Icons.fact_check,
        label: t('navApprovals'),
      ),
      () => ApprovalsPage(session: widget.session),
    ),
    _Entry(
      'reports',
      PicPosDestination(
        icon: Icons.analytics_outlined,
        selectedIcon: Icons.analytics,
        label: t('navReports'),
      ),
      () => ReportsPage(session: widget.session),
    ),
    _Entry(
      'operations',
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
    ),
    _Entry(
      'notifications',
      // The bar's destination holds an icon and a text only, so the unread
      // count is written into the label and the icon turns «active».
      PicPosDestination(
        icon: unread > 0
            ? Icons.notifications_active_outlined
            : Icons.notifications_outlined,
        selectedIcon: unread > 0
            ? Icons.notifications_active
            : Icons.notifications,
        label: unread > 0
            ? t('ntTabCount', {'label': t('navNotifications'), 'n': unread})
            : t('navNotifications'),
      ),
      () => NotificationsPage(session: widget.session),
    ),
    _Entry(
      'settings',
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
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session.notifications,
    builder: (context, _) => _scaffold(context),
  );

  Widget _scaffold(BuildContext context) {
    final t = S.of(context);
    final all = _entries(t, widget.session.notifications.unread);
    // Full-map indexes of the destinations that are shown.
    final shown = [
      for (var i = 0; i < all.length; i++)
        if (!all[i].hidden) i,
    ];
    var current = _index;
    if (!shown.contains(current)) current = 0;
    // On a phone the last tab stays «المزيد» (it holds Settings): the bar then
    // has five tabs, the most Material 3 recommends; the rail keeps the plain
    // «الإعدادات».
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
