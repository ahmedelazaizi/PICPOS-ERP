import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../l10n/strings.dart';
import '../sync/wh_outbox.dart';

/// Hero bar of the root pages (Home, Documents): title, the connection status
/// from [sync] (when given) and the page's own actions. Display only: the
/// status reads the same [WhSyncState] the offline banner reads.
class WhHeroBar extends StatelessWidget {
  const WhHeroBar({super.key, required this.title, this.sync, this.actions = const []});
  final String title;
  final WhSyncState? sync;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final s = sync;
    if (s == null) return PicPosHeroBar(title: title, actions: actions);
    final t = S.of(context);
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => PicPosHeroBar(
        title: title,
        status: StatusPill(
          key: const Key('hero.status'),
          label: t(s.needsLogin ? 'statusNeedsLogin' : s.online ? 'statusOnline' : 'statusOffline'),
          tone: s.online && !s.needsLogin ? PicPosTone.success : PicPosTone.warning,
        ),
        actions: actions,
      ),
    );
  }
}
