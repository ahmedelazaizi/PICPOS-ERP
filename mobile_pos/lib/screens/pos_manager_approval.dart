import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart' show Tr;
import '../l10n/strings.dart';
import '../l10n/user_facing_error.dart';
import '../sales/pos_approval_gate.dart';

/// One plain Arabic/English message per reason the office gives for refusing a
/// manager approval (`/api/approvals/grant`). Unknown codes keep the generic one.
const _approvalMessageKeys = <String, String>{
  'invalid_credentials': 'approvalInvalidCredentials',
  'self_approval': 'approvalSelf',
  'approver_not_authorised': 'approvalNotAuthorised',
  'branch_access_denied': 'approvalBranchDenied',
  'password_change_required': 'approvalPasswordChange',
  'not_ready': 'approvalNotReady',
  'session_required': 'approvalSessionRequired',
};

/// The text for [error]; `locked_out` says how long the lock still lasts.
String approvalErrorMessage(Tr t, M1PosApiError error) {
  if (error.code == 'locked_out') {
    final seconds = error.retryAfterSeconds;
    if (seconds == null || seconds <= 0) return t('approvalLockedSoon');
    return t('approvalLockedMinutes', {'minutes': '${(seconds + 59) ~/ 60}'});
  }
  if (error.kind == ApiErrorKind.network) return t('shiftOfficeRequired');
  return t(_approvalMessageKeys[error.code] ?? 'shiftApprovalFailed');
}
Future<T> withPosApproval<T>(BuildContext context, M1PosApiClient api,
  Future<T> Function(String? proof) submit) async {
  try {
    return await submit(null);
  } on M1PosApiError catch (error) {
    final verdict = posApprovalVerdict(error);
    if (verdict == PosApprovalVerdict.roleDenied) throw posRoleDeniedError(error);
    final permission = permissionFromErrorCode(error.code);
    if (verdict != PosApprovalVerdict.askManager || permission == null || !context.mounted) rethrow;
    final proof = await showDialog<String>(context: context,
      builder: (_) => _ApprovalDialog(api: api, permission: permission));
    if (proof == null) rethrow;
    return submit(proof);
  }
}

class _ApprovalDialog extends StatefulWidget {
  const _ApprovalDialog({required this.api, required this.permission});
  final M1PosApiClient api;
  final String permission;
  @override
  State<_ApprovalDialog> createState() => _ApprovalDialogState();
}

class _ApprovalDialogState extends State<_ApprovalDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  M1PosApiError? _failure;
  @override
  void dispose() { _username.dispose(); _password.dispose(); super.dispose(); }

  Future<void> _approve() async {
    setState(() { _busy = true; _failure = null; });
    try {
      final proof = await widget.api.grantApproval(permission: widget.permission,
        username: _username.text.trim(), password: _password.text);
      if (mounted) Navigator.pop(context, proof);
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _failure = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return AlertDialog(title: Text(t('paymentApproval')),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t('paymentDenied')),
          // The permission in words; the raw code only for unlabelled ones in debug.
          if (permissionLabel(context, widget.permission) != null)
            Text(permissionLabel(context, widget.permission)!)
          else if (userFacingErrorShowsDetail)
            Text(widget.permission, textDirection: TextDirection.ltr),
          TextField(controller: _username, enabled: !_busy,
            decoration: InputDecoration(labelText: t('approvalManagerUsername'))),
          TextField(controller: _password, enabled: !_busy, obscureText: true,
            autocorrect: false, enableSuggestions: false,
            decoration: InputDecoration(labelText: t('approvalManagerPassword'),
              helperText: t('approvalPasswordHelp'), helperMaxLines: 2)),
          if (_failure != null) Text(approvalErrorMessage(t, _failure!),
            key: const Key('approval-error')),
        ])), actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(t('cancel'))),
        FilledButton(onPressed: _busy ? null : _approve, child: Text(t('paymentApproval'))),
      ]);
  }
}
