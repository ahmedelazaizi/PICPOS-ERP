import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/material.dart' hide visibleForTesting;
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';

class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({super.key, required this.session})
    : _actionsEnabled = false;

  @visibleForTesting
  const ApprovalsPage.withActionsForTesting({super.key, required this.session})
    : _actionsEnabled = true;

  final AdminSession session;
  final bool _actionsEnabled;

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  final Set<String> _busy = {};
  final Map<String, String> _states = {};
  final Map<String, CommandRequest> _requests = {};
  final Set<String> _terminal = {};
  final Random _random = Random.secure();

  String _commandId() => List.generate(
    16,
    (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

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
    if (!widget._actionsEnabled) return;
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
    final request = CommandRequest(
      commandId: _commandId(),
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
    if (!mounted) return;
    setState(() {
      _requests[key] = request;
      _states[key] = t('approvalSubmitting');
    });
    await _sendOrPoll(key, request, poll: false);
  }

  Future<void> _sendOrPoll(
    String key,
    CommandRequest request, {
    required bool poll,
  }) async {
    if (!widget._actionsEnabled ||
        _busy.contains(key) ||
        _terminal.contains(key)) {
      return;
    }
    final t = S.of(context);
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
          ? await client.pollCommand(request.commandId)
          : await client.submitCommand(request);
      if (result.status == RemoteStatus.queued ||
          result.status == RemoteStatus.delivered ||
          result.status == RemoteStatus.executing) {
        if (mounted) {
          setState(() => _states[key] = _statusText(t, result.status));
        }
        result = await client.pollCommand(request.commandId);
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
      if (mounted) {
        setState(() {
          _states[key] = switch (error.kind) {
            ApiErrorKind.forbidden => t('approvalPermissionDenied'),
            ApiErrorKind.conflict => t('approvalStale'),
            ApiErrorKind.network ||
            ApiErrorKind.unavailable => t('approvalNetworkError'),
            _ => error.code,
          };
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
              : t('approvalRejected'),
        RemoteStatus.expired => t('approvalExpired'),
      };

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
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
        rows.add(
          ListTile(
            title: Text('${entry['summary'] ?? entry['ref'] ?? ''}'),
            subtitle: Text(
              '$kind · ${entry['ref'] ?? id}${_states[key] == null ? '' : ' · ${_states[key]}'}',
            ),
            trailing: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${entry['amount'] ?? ''}'),
                if (widget._actionsEnabled && canAct) ...[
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
                if (widget._actionsEnabled &&
                    outstanding != null &&
                    !_terminal.contains(key))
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
