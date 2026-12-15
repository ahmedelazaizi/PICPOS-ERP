import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../app_lock.dart' show requireCommandPin;
import '../l10n/command_strings.dart';
import '../l10n/strings.dart';
import 'admin_header.dart';
import 'approval_card.dart';
import 'dashboard_parts.dart' show InlineEmptyState;
import 'package:picpos_permissions/picpos_permissions.dart';

/// How often a phone that is not yet enabled re-reads the office computer's
/// signed device list, so the checklist turns «مفعَّل» by itself (D28).
const kReadinessPoll = Duration(seconds: 5);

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
  bool _restoredPending = false;
  Timer? _readinessTimer;
  bool _polling = false;
  bool _sawNotReady = false;

  void _markTerminal(String key) {
    _terminal.add(key);
    unawaited(widget.session.forgetPendingCommand(key));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restoredPending) return;
    _restoredPending = true;
    unawaited(_restorePending());
    _readinessTimer = Timer.periodic(kReadinessPoll, (_) => _pollReadiness());
  }

  @override
  void dispose() {
    _readinessTimer?.cancel();
    super.dispose();
  }

  /// Re-reads the signed snapshots while the phone is not enabled yet. Errors
  /// are ignored here: the page keeps the checklist and tries again.
  Future<void> _pollReadiness() async {
    final session = widget.session;
    if (_polling || !mounted || session.commandsReady) return;
    if (!session.loggedIn || session.verifier == null) return;
    _polling = true;
    try {
      await session.refresh();
    } on Object {
      // keep waiting
    } finally {
      _polling = false;
    }
  }

  /// Signed commands that outlived a restart come back with their cancel
  /// button; each is polled once to learn its real state (review M2).
  Future<void> _restorePending() async {
    final saved = await widget.session.loadPendingCommands();
    if (!mounted || saved.isEmpty) return;
    for (final entry in saved.entries) {
      final exp = entry.value.envelope['exp'];
      setState(() {
        _requests[entry.key] = entry.value;
        if (exp is int) {
          _expires[entry.key] = DateTime.fromMillisecondsSinceEpoch(exp);
        }
      });
    }
    for (final entry in saved.entries) {
      if (!mounted) return;
      await _sendOrPoll(entry.key, entry.value, poll: true);
    }
  }

  ({String idKey, String permission})? _action(String kind) => switch (kind) {
    SnapshotKinds.approvalsSalesReturns => (
      idKey: 'draftId',
      permission: Perm.salesReturnApprove,
    ),
    SnapshotKinds.approvalsPurchaseReturns => (
      idKey: 'draftId',
      permission: Perm.purchasesReturnApprove,
    ),
    SnapshotKinds.approvalsLeave => (
      idKey: 'requestId',
      permission: Perm.hrLeaveApprove,
    ),
    SnapshotKinds.approvalsPayroll => (
      idKey: 'runId',
      permission: Perm.hrPayrollApprove,
    ),
    SnapshotKinds.approvalsJournals => (
      idKey: 'entryId',
      permission: Perm.accountingJournalApprove,
    ),
    _ => null,
  };

  /// The edition module an approval category belongs to (null = in every
  /// edition). Leave and payroll are HR; journal entries are accounting.
  String? _editionModule(String kind) => switch (kind) {
    SnapshotKinds.approvalsLeave || SnapshotKinds.approvalsPayroll => 'hr',
    SnapshotKinds.approvalsJournals => 'accounting',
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
          scrollable: true,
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
        () => _states[key] = switch (error.message) {
          'pin_required' || 'weak_command_pin' => t('cmd_pin_required'),
          'clock_skew' => t('cmdClockSkew'),
          _ => t('cmdSigningUnavailable'),
        },
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      _requests[key] = signed;
      _states[key] = t('approvalSubmitting');
    });
    await widget.session.savePendingCommand(key, signed);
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
            _markTerminal(key);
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
            _markTerminal(key);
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
    // The clock is learned at login only (review I1); a command answer's
    // serverTime never moves it.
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
            _markTerminal(key);
          }
        });
      }
    } on ApiError catch (error) {
      if (error.kind == ApiErrorKind.deviceRevoked) {
        await widget.session.wipe();
      } else if (error.kind == ApiErrorKind.unauthorized) {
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
    ApiErrorKind.forbidden =>
      error.isEditionNotEnabled
          ? t('cmd_edition_not_enabled')
          : error.code == 'approval_required'
          ? t('cmd_approval_required')
          : t('approvalPermissionDenied'),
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
    if (!enabled) _sawNotReady = true;
    final rows = <Widget>[];
    final edition = widget.session.edition;
    for (final kind in SnapshotKinds.approvals) {
      final module = _editionModule(kind);
      if (module != null && edition.isBlocked(module)) continue;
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
        final amount = '${entry['amount'] ?? ''}';
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: PicPosSpacing.sm),
            child: ApprovalCard(
              title: '${entry['summary'] ?? entry['ref'] ?? ''}',
              meta:
                  '${t(approvalKindKey(kind))} · ${entry['ref'] ?? id}${state == null ? '' : ' · $state'}',
              amount: amount,
              busy: _busy.contains(key),
              actions: [
                if (enabled && canAct) ...[
                  ApprovalDecisionButton.reject(
                    key: Key('approval.reject.$key'),
                    label: t('reject'),
                    onPressed: _busy.contains(key)
                        ? null
                        : () => _decide(entry, kind, false),
                  ),
                  ApprovalDecisionButton.approve(
                    key: Key('approval.approve.$key'),
                    label: t('approve'),
                    onPressed: _busy.contains(key)
                        ? null
                        : () => _decide(entry, kind, true),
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
              ],
            ),
          ),
        );
      }
    }
    final phone = MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminHeader(
          title: t('navApprovals'),
          subtitle: t('approvalsSub'),
          icon: Icons.fact_check_outlined,
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.all(
              phone ? PicPosSpacing.md : PicPosSpacing.gutter,
            ),
            children: [
              if (!enabled && rows.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: PicPosSpacing.md),
                  child: _ReadinessChecklist(
                    key: const Key('approval.notReady'),
                    session: widget.session,
                    onCheck: _pollReadiness,
                  ),
                )
              else if (enabled && _sawNotReady && rows.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: PicPosSpacing.md),
                  child: Text(t('cmdReadyNow'), key: const Key('approval.ready')),
                ),
              if (rows.isEmpty)
                InlineEmptyState(
                  icon: Icons.fact_check_outlined,
                  title: t('noPendingApprovals'),
                )
              else
                for (final row in rows)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 840),
                      child: row,
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One line per missing condition of «الاعتماد من الهاتف» (D28), each with its
/// own state, re-read every [kReadinessPoll] by the page.
class _ReadinessChecklist extends StatelessWidget {
  const _ReadinessChecklist({
    super.key,
    required this.session,
    required this.onCheck,
  });

  final AdminSession session;
  final Future<void> Function() onCheck;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final steps = <(String, String, bool)>[
      (
        'verify',
        session.deviceVerified && !session.commandsV2
            ? 'cmdStepDesktop'
            : 'cmdStepVerify',
        session.commandsV2,
      ),
      ('pin', 'cmdStepPin', session.localPinConfigured),
    ];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(t('cmdNotReadyTitle')),
        const SizedBox(height: PicPosSpacing.sm),
        for (final (id, text, done) in steps)
          Padding(
            padding: const EdgeInsets.only(bottom: PicPosSpacing.xs),
            child: Row(
              key: Key('approval.step.$id.${done ? 'done' : 'todo'}'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  done ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 20,
                  color: done ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: PicPosSpacing.sm),
                Expanded(child: Text(t(text))),
              ],
            ),
          ),
        Text(
          t('cmdAutoCheck'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        TextButton(
          key: const Key('approval.checkNow'),
          onPressed: onCheck,
          child: Text(t('cmdCheckNow')),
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
    scrollable: true,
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
