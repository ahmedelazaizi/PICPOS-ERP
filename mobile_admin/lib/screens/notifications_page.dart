import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/command_strings.dart';
import '../l10n/strings.dart';
import '../notifications/app_notification.dart';
import 'admin_header.dart';

/// The wording of one notification in the current language.
String notificationText(Tr t, AppNotification n) => switch (n.kind) {
  NotificationKind.approval => t('ntApproval', {
    'what': '${t(approvalKindKey(n.sub ?? ''))} · ${n.arg ?? ''}',
  }),
  NotificationKind.officeOffline => t('ntOffline', {'n': n.minutes ?? 0}),
  NotificationKind.staleData => t('ntStale', {'n': n.minutes ?? 0}),
  NotificationKind.unverified => t('ntUnverified'),
  NotificationKind.commandDone => t('ntCommandDone'),
  NotificationKind.commandExpired => t('ntCommandExpired'),
  NotificationKind.commandRejected => _rejected(t, n.arg),
};

String _rejected(Tr t, String? reason) {
  if (reason == null || reason.isEmpty) return t('ntCommandRejectedNoReason');
  final key = commandReasonKey(reason);
  return t('ntCommandRejected', {'reason': key == null ? reason : t(key)});
}

IconData _icon(NotificationKind kind) => switch (kind) {
  NotificationKind.approval => Icons.fact_check_outlined,
  NotificationKind.officeOffline => PicPosIcons.offline,
  NotificationKind.staleData => Icons.schedule,
  NotificationKind.unverified => Icons.gpp_maybe_outlined,
  NotificationKind.commandDone => Icons.task_alt,
  NotificationKind.commandRejected => Icons.block,
  NotificationKind.commandExpired => Icons.timer_off_outlined,
};

String _stamp(DateTime at) {
  final l = at.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
}

/// «الإشعارات»: the list the phone itself derived. It says plainly that
/// nothing reaches the phone while the app is closed.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, required this.session, this.embedded = false});
  final AdminSession session;

  /// Inside the «النشاط» tab, which already has its own header.
  final bool embedded;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.session.notifications.load().catchError((Object _) {}));
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final center = widget.session.notifications;
    final phone = MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium;
    final edge = phone ? PicPosSpacing.md : PicPosSpacing.gutter;
    return ListenableBuilder(
      listenable: center,
      builder: (context, _) {
        final items = center.items;
        final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: context.picposMuted,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.embedded)
              AdminHeader(
                title: t('navNotifications'),
                subtitle: t('notificationsSub'),
                icon: Icons.notifications_outlined,
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(edge),
                children: [
                  PicPosBlock(
                    title: t('ntNotWhenClosed'),
                    child: Text(t('ntNotWhenClosedHint'), style: muted),
                  ),
                  const SizedBox(height: PicPosSpacing.md),
                  if (items.isEmpty)
                    InlineEmptyStateText(message: t('ntEmpty'))
                  else ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t('ntUnreadCount', {'n': center.unread}),
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                        ),
                        TextButton(
                          key: const Key('notifications.markAllRead'),
                          onPressed: center.unread == 0
                              ? null
                              : () => unawaited(center.markAllRead()),
                          child: Text(t('ntMarkAllRead')),
                        ),
                      ],
                    ),
                    for (final n in items)
                      Card(
                        key: Key('notification.${n.id}'),
                        child: ListTile(
                          leading: Icon(_icon(n.kind)),
                          title: Text(
                            notificationText(t, n),
                            style: n.read
                                ? null
                                : const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(_stamp(n.at), style: muted),
                          trailing: n.read
                              ? null
                              : const Icon(Icons.circle, size: 10),
                          onTap: () => unawaited(center.markRead(n.id)),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A single muted line for an empty list, as tall as its text.
class InlineEmptyStateText extends StatelessWidget {
  const InlineEmptyStateText({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: PicPosSpacing.lg),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: context.picposMuted,
      ),
    ),
  );
}
