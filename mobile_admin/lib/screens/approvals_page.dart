import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../app_lock.dart' show requireCommandPin;
import '../l10n/command_strings.dart';
import '../l10n/strings.dart';

class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({super.key, required this.session});

  final AdminSession session;

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  final Set<String> _busy = {};
  final Map<String, String> _states = {};

  /// The signed bytes of each outstanding command: every retry re-sends them
  /// unchanged (same id, same signature), never a re-signed copy.
  final Map<String, SignedCommand> _requests = {};
  final Map<String, DateTime> _expires = {};
  final Set<String> _cancellable = {};
  final Set<String> _terminal = {};

  ({String idKey, String permission})? _action(String kind) => switch (kind) {
    SnapshotKinds.approvalsSalesReturns => (
      idKey: 'draftId',
      permission: 'sales_return_approve',
    ),
    SnapshotKinds.approvalsPurchaseReturns => (
      idKey: 'draftId',
      permission: 'purchases_return_approve',
    ),
    SnapshotKinds.approvalsLeave => (
      idKey: 'requestId',
      permission: 'hr_leave_approve',
    ),
    SnapshotKinds.approvalsPayroll => (
      idKey: 'runId',
      permission: 'hr_payroll_approve',
    ),
    SnapshotKinds.approvalsJournals => (
      idKey: 'entryId',
      permission: 'approve_journal',
    ),
    _ => null,
  };

  Future<void> _decide(Map entry, String kind, bool approve) async {
    if (!widget.session.commandsReady) return;
    final t = S.of(context);
    final action = _action(kind)!;
    final id = '${entry[action.idKey] ?? entry['id'] ?? ''}';
    final key = '$kind:$id';
    if (id.isEmpty || _busy.contains(key) || _requests.containsKey(key)) return;
    String? reason;
    if (!approve) {
      reason = await showDialog<String>(
        context: context,
        builder: (context) => _RejectReasonDialog(
          title: t('rejectApproval'),
          label: t('rejectionReason'),
          cancelLabel: t('cancel'),
          rejectLabel: t('reject'),
        ),
      );
      if (reason == null || reason.trim().isEmpty) return;
    } else {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(t('approveApproval')),
          content: Text('${entry['summary'] ?? ''}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(t('approve')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    // PIN once per 5-minute window, before anything is signed or sent. A retry
    // of an already signed command (_sendOrPoll) never asks again.
    if (!mounted) return;
    if (!await requireCommandPin(context, widget.session)) return;
    if (!mounted) return;
    final SignedCommand signed;
    try {
      signed = await widget.session.signCommand(
        id: newCommandId(),
        type: switch (kind) {
          SnapshotKinds.approvalsSalesReturns =>
            '${approve ? 'approve' : 'reject'}.sales_return_draft',
          SnapshotKinds.approvalsPurchaseReturns =>
            '${approve ? 'approve' : 'reject'}.purchase_return_draft',
          SnapshotKinds.approvalsLeave =>
            'leave.${approve ? 'approve' : 'reject'}',
          SnapshotKinds.approvalsPayroll =>
            'payroll.${approve ? 'approve' : 'reject'}',
          SnapshotKinds.approvalsJournals =>
            'journal.${approve ? 'approve' : 'reject'}',
          _ => throw StateError('unsupported_approval_kind'),
        },
        params: {
          action.idKey: id,
          'branchId': entry['branchId'],
          if (!approve) 'reason': reason,
        }..removeWhere((_, value) => value == null),
        expectedVersion: (entry['version'] ?? entry['expectedVersion'])
            ?.toString(),
      );
    } on StateError catch (error) {
      if (!mounted) return;
      setState(
        () => _states[key] = error.message == 'pin_required'
            ? t('cmd_pin_required')
            : t('cmdSigningUnavailable'),
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _requests[key] = signed;
      _states[key] = t('approvalSubmitting');
    });
    await _sendOrPoll(key, signed, poll: false);
  }

  Future<void> _sendOrPoll(
    String key,
    SignedCommand command, {
    required bool poll,
  }) async {
    if (!widget.session.commandsReady ||
        _busy.contains(key) ||
        _terminal.contains(key)) {
      return;
    }
    final t = S.of(context);
    final commandId = '${command.envelope['id']}';
    setState(() {
      _busy.add(key);
      _states[key] = poll ? t('approvalProgress') : t('approvalSubmitting');
    });
    try {
      final client = widget.session.client;
      if (client == null || !widget.session.loggedIn) {
        throw ApiError.network(StateError('offline'));
      }
      var result = poll
          ? await client.pollCommand(commandId)
          : await client.submitSignedCommand(command);
      _learn(key, result);
      if (result.status == RemoteStatus.queued ||
          result.status == RemoteStatus.delivered ||
          result.status == RemoteStatus.executing) {
        if (mounted) {
          setState(() => _states[key] = _statusText(t, result.status));
        }
        result = await client.pollCommand(commandId);
        _learn(key, result);
      }
      if (mounted) {
        setState(() {
          _states[key] = _statusText(t, result.status, result.reason);
          if (result.status == RemoteStatus.done ||
              result.status == RemoteStatus.rejected ||
              result.status == RemoteStatus.expired) {
            _terminal.add(key);
          }
        });
      }
    } on ApiError catch (error) {
      // A rejected session or a revoked device ends the session here instead
      // of leaving a dead screen that only shows an error code.
      if (error.kind == ApiErrorKind.deviceRevoked) {
        await widget.session.wipe();
      } else if (error.kind == ApiErrorKind.unauthorized) {
        await widget.session.clearSession();
      }
      if (mounted) {
        setState(() {
          _states[key] = _apiErrorText(t, error);
          if (error.kind != ApiErrorKind.network &&
              error.kind != ApiErrorKind.unavailable) {
            _terminal.add(key);
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  /// Keeps the clock, the expiry and whether the command can still be
  /// cancelled (only while the cloud still holds it as `queued`).
  void _learn(String key, RemoteResult result) {
    widget.session.syncClock(result.serverTime);
    final expiresAt = result.expiresAt;
    if (expiresAt != null) _expires[key] = expiresAt;
    if (result.status == RemoteStatus.queued) {
      _cancellable.add(key);
    } else {
      _cancellable.remove(key);
    }
  }

  Future<void> _cancel(String key, SignedCommand command) async {
    if (_busy.contains(key)) return;
    final t = S.of(context);
    setState(() => _busy.add(key));
    try {
      final result = await widget.session.client!.cancelCommand(
        '${command.envelope['id']}',
      );
      _learn(key, result);
      if (mounted) {
        setState(() {
          _states[key] = _statusText(t, result.status, result.reason);
          if (result.status == RemoteStatus.expired ||
              result.status == RemoteStatus.rejected ||
              result.status == RemoteStatus.done) {
            _terminal.add(key);
          }
        });
      }
    } on ApiError catch (error) {
      if (error.kind == ApiErrorKind.unauthorized) {
        await widget.session.clearSession();
      }
      if (mounted) {
        setState(() {
          _states[key] = error.kind == ApiErrorKind.conflict
              ? t('cmdCancelNotPossible')
              : _apiErrorText(t, error);
          if (error.kind == ApiErrorKind.conflict) _cancellable.remove(key);
        });
      }
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  String _apiErrorText(Tr t, ApiError error) => switch (error.kind) {
    ApiErrorKind.unauthorized ||
    ApiErrorKind.deviceRevoked => t('sessionExpired'),
    ApiErrorKind.forbidden => t('approvalPermissionDenied'),
    ApiErrorKind.conflict => t('approvalStale'),
    ApiErrorKind.network ||
    ApiErrorKind.unavailable => t('approvalNetworkError'),
    _ => _reasonText(t, error.code) ?? t('approvalRejected'),
  };

  /// Human text for a rejection code; null when the code is unknown (a raw
  /// code is never shown to the user).
  String? _reasonText(Tr t, String? reason) {
    final key = commandReasonKey(reason);
    return key == null ? null : t(key);
  }

  String _statusText(Tr t, RemoteStatus status, [String? reason]) =>
      switch (status) {
        RemoteStatus.queued || RemoteStatus.delivered => t('approvalQueued'),
        RemoteStatus.executing => t('approvalProgress'),
        RemoteStatus.done => t('approvalDone'),
        RemoteStatus.rejected =>
          reason == 'permission_denied'
              ? t('approvalPermissionDenied')
              : reason == 'stale'
              ? t('approvalStale')
              : _reasonText(t, reason) ?? t('approvalRejected'),
        RemoteStatus.expired => switch (reason) {
          'cancelled' => t('cmd_cancelled'),
          'device_revoked' => t('cmd_device_revoked'),
          'user_disabled' => t('cmd_user_disabled'),
          _ => t('approvalExpired'),
        },
      };

  /// «ينتهي خلال N يوم/ساعة/دقيقة» on the cloud-corrected clock.
  String _left(Tr t, DateTime expiresAt) {
    final left = expiresAt.difference(widget.session.correctedNow);
    if (left.inDays >= 1) return t('cmdExpiresDays', {'n': left.inDays});
    if (left.inHours >= 1) return t('cmdExpiresHours', {'n': left.inHours});
    return t('cmdExpiresMinutes', {'n': left.inMinutes < 1 ? 1 : left.inMinutes});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) => _buildPage(context),
  );

  Widget _buildPage(BuildContext context) {
    final t = S.of(context);
    final enabled = widget.session.commandsReady;
    final rows = <Widget>[];
    for (final kind in SnapshotKinds.approvals) {
      final snapshot = widget.session.snapshots?.find(kind);
      if (snapshot?.payload is! Map) continue;
      final entries = (snapshot!.payload as Map)['items'];
      if (entries is! List) continue;
      final action = _action(kind);
      for (final raw in entries) {
        if (raw is! Map) continue;
        final entry = raw.cast<String, Object?>();
        final id = action == null
            ? '${entry['id'] ?? ''}'
            : '${entry[action.idKey] ?? entry['id'] ?? ''}';
        final key = '$kind:$id';
        final permission =
            action != null &&
            widget.session.permissions.contains(action.permission);
        final pending =
            entry['status'] == null ||
            const [
              'pending',
              'draft',
              'reviewed',
              'approved',
            ].contains(entry['status']);
        final canAct =
            permission &&
            pending &&
            id.isNotEmpty &&
            !_requests.containsKey(key);
        final outstanding = _requests[key];
        final expires = _expires[key];
        final waiting =
            outstanding != null &&
            !_terminal.contains(key) &&
            _cancellable.contains(key) &&
            expires != null;
        final state = waiting
            ? t('cmdWaitingDesktop', {'left': _left(t, expires)})
            : _states[key];
        rows.add(
          ListTile(
            title: Text('${entry['summary'] ?? entry['ref'] ?? ''}'),
            subtitle: Text(
              '$kind · ${entry['ref'] ?? id}${state == null ? '' : ' · $state'}',
            ),
            trailing: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${entry['amount'] ?? ''}'),
                if (enabled && canAct) ...[
                  IconButton(
                    tooltip: t('approve'),
                    onPressed: _busy.contains(key)
                        ? null
                        : () => _decide(entry, kind, true),
                    icon: const Icon(Icons.check_circle_outline),
                  ),
                  IconButton(
                    tooltip: t('reject'),
                    onPressed: _busy.contains(key)
                        ? null
                        : () => _decide(entry, kind, false),
                    icon: const Icon(Icons.cancel_outlined),
                  ),
                ],
                if (outstanding != null &&
                    !_terminal.contains(key) &&
                    _cancellable.contains(key))
                  TextButton(
                    key: Key('approval.cancel.$key'),
                    onPressed: _busy.contains(key)
                        ? null
                        : () => _cancel(key, outstanding),
                    child: Text(t('cmdCancel')),
                  ),
                if (enabled && outstanding != null && !_terminal.contains(key))
                  TextButton(
                    onPressed: _busy.contains(key)
                        ? null
                        : () => _sendOrPoll(
                            key,
                            outstanding,
                            poll: _states[key] != t('approvalNetworkError'),
                          ),
                    child: Text(
                      _states[key] == t('approvalNetworkError')
                          ? t('approvalRetry')
                          : t('approvalPoll'),
                    ),
                  ),
                if (_busy.contains(key))
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PicPosPageHeader(
          title: t('navApprovals'),
          subtitle: t('approvalsSub'),
          icon: Icons.fact_check_outlined,
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(PicPosSpacing.lg),
            children: [
              if (!enabled && rows.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: PicPosSpacing.md),
                  child: Text(t('cmdNotReady'), key: const Key('approval.notReady')),
                ),
              if (rows.isEmpty) Text(t('noPendingApprovals')) else ...rows,
            ],
          ),
        ),
      ],
    );
  }
}

class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog({
    required this.title,
    required this.label,
    required this.cancelLabel,
    required this.rejectLabel,
  });

  final String title;
  final String label;
  final String cancelLabel;
  final String rejectLabel;

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      autofocus: true,
      maxLines: 3,
      decoration: InputDecoration(labelText: widget.label),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(widget.cancelLabel),
      ),
      FilledButton(
        onPressed: () {
          final reason = _controller.text.trim();
          if (reason.isNotEmpty) Navigator.pop(context, reason);
        },
        child: Text(widget.rejectLabel),
      ),
    ],
  );
}
