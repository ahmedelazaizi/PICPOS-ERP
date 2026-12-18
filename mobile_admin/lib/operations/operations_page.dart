import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import '../screens/admin_header.dart';
import 'operations_controller.dart';
import 'operations_format.dart';
import 'operations_widgets.dart';

/// «العمليات»: the log of what this manager sent from this phone, grouped by
/// day, with the commands not yet sent on top. The cloud answers with this
/// user's and this device's commands only.
class OperationsPage extends StatefulWidget {
  const OperationsPage({super.key, required this.session, this.embedded = false});
  final AdminSession session;

  /// Inside the «النشاط» tab: the tab already has its own header.
  final bool embedded;

  @override
  State<OperationsPage> createState() => _OperationsPageState();
}

class _OperationsPageState extends State<OperationsPage> {
  late final OperationsController _c = OperationsController(widget.session);
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_c.load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _c.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.hasClients &&
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 200) {
      unawaited(_c.loadMore());
    }
  }

  Future<void> _cancel(CommandHistoryEntry e) async {
    final t = S.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    final error = await _c.cancel(e);
    if (!mounted) return;
    messenger?.showSnackBar(
      SnackBar(
        content: Text(error == null ? t('opCancelled') : t('cmdCancelNotPossible')),
      ),
    );
  }

  Future<void> _details(CommandHistoryEntry e) => showOperationDetails(
    context,
    entry: e,
    onCancel: e.status == RemoteStatus.queued ? () => _cancel(e) : null,
  );

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final phone = MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium;
    final edge = phone ? PicPosSpacing.md : PicPosSpacing.gutter;
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.picposMuted,
    );
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final now = DateTime.now();
        final rows = <Widget>[];
        DateTime? day;
        for (final e in _c.visible) {
          final l = e.createdAt.toLocal();
          if (day == null ||
              day.year != l.year ||
              day.month != l.month ||
              day.day != l.day) {
            day = l;
            rows.add(
              Padding(
                key: Key('operations.day.${l.year}-${l.month}-${l.day}'),
                padding: const EdgeInsets.only(top: PicPosSpacing.md),
                child: Text(
                  dayHeading(t, e.createdAt, now),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
            );
          }
          rows.add(
            OperationTile(
              entry: e,
              onTap: () => unawaited(_details(e)),
              onCancel: e.status == RemoteStatus.queued
                  ? () => unawaited(_cancel(e))
                  : null,
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!widget.embedded)
              AdminHeader(
                title: t('navOperations'),
                subtitle: t('operationsSub'),
                icon: Icons.receipt_long_outlined,
                status: _c.updatedAt != null
                    ? AsOfBadge(asOf: _c.updatedAt!, now: now)
                    : null,
                showRefresh: true,
                onRefresh: widget.session.loggedIn ? () => unawaited(_c.load()) : null,
                refreshLabel: t('refresh'),
              ),
            Expanded(
              child: ListView(
                key: const Key('operations.list'),
                controller: _scroll,
                padding: EdgeInsets.all(edge),
                children: [
                  if (widget.embedded && _c.updatedAt != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: AsOfBadge(asOf: _c.updatedAt!, now: now),
                      ),
                    ),
                  if (_c.updatedAt != null)
                    Text('${t('rpUpdated')}: ${stampText(_c.updatedAt!)}', style: muted),
                  if (_c.error != null)
                    Text('${t('requestFailed')}: ${S.errorText(context, _c.error!)}'),
                  if (_c.unavailable)
                    PicPosBlock(
                      title: t('opUnavailable'),
                      child: Text(t('opUnavailableHint'), style: muted),
                    ),
                  if (_c.pending.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: PicPosSpacing.md),
                      child: Text(
                        t('opLocalTitle'),
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    for (final p in _c.pending) PendingTile(command: p),
                  ],
                  if (!_c.unavailable) ...[
                    const SizedBox(height: PicPosSpacing.sm),
                    Wrap(
                      spacing: PicPosSpacing.sm,
                      runSpacing: PicPosSpacing.xs,
                      children: [
                        ChoiceChip(
                          key: const Key('operations.filter.all'),
                          label: Text(t('opFilterAll')),
                          selected: _c.filter == null,
                          onSelected: (_) => _c.setFilter(null),
                        ),
                        for (final s in RemoteStatus.values)
                          ChoiceChip(
                            key: Key('operations.filter.${s.name}'),
                            label: Text(operationStatusText(t, s.name)),
                            selected: _c.filter == s,
                            onSelected: (_) => _c.setFilter(s),
                          ),
                      ],
                    ),
                    if (_c.loading && _c.items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(PicPosSpacing.lg),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (rows.isEmpty && _c.error == null)
                      Padding(
                        padding: const EdgeInsets.all(PicPosSpacing.lg),
                        child: Text(t('opEmpty'), textAlign: TextAlign.center, style: muted),
                      ),
                    ...rows,
                    if (_c.skipped > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: PicPosSpacing.sm),
                        child: Text(t('opSkipped', {'n': _c.skipped}), style: muted),
                      ),
                    if (_c.loadingMore)
                      const Padding(
                        padding: EdgeInsets.all(PicPosSpacing.md),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_c.hasMore)
                      TextButton(
                        key: const Key('operations.loadMore'),
                        onPressed: () => unawaited(_c.loadMore()),
                        child: Text(t('opLoadMore')),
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
