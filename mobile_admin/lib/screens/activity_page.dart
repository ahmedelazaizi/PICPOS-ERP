import 'package:flutter/material.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import '../operations/operations_page.dart';
import 'admin_header.dart';
import 'notifications_page.dart';

/// «النشاط»: on a phone the bar has room for five tabs, so «الإشعارات» and
/// «العمليات» share one tab with two inner tabs. [initialTab] 0 =
/// notifications, 1 = operations.
class ActivityPage extends StatelessWidget {
  const ActivityPage({super.key, required this.session, this.initialTab = 0});
  final AdminSession session;
  final int initialTab;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab.clamp(0, 1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminHeader(
            title: t('navActivity'),
            subtitle: t('activitySub'),
            icon: Icons.history,
          ),
          TabBar(
            key: const Key('activity.tabs'),
            tabs: [
              Tab(key: const Key('activity.tab.notifications'), text: t('navNotifications')),
              Tab(key: const Key('activity.tab.operations'), text: t('navOperations')),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                NotificationsPage(session: session, embedded: true),
                OperationsPage(session: session, embedded: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
