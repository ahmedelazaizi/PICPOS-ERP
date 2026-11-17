import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import '../l10n/strings.dart';
import '../l10n/user_facing_error.dart';

Future<T> withPosApproval<T>(BuildContext context, M1PosApiClient api,
  Future<T> Function(String? proof) submit) async {
  try {
    return await submit(null);
  } on M1PosApiError catch (error) {
    final permission = permissionFromErrorCode(error.code);
    if (error.error.status != 403 || permission == null || !context.mounted) rethrow;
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
  String? _error;
  @override
  void dispose() { _username.dispose(); _password.dispose(); super.dispose(); }

  Future<void> _approve() async {
    setState(() { _busy = true; _error = null; });
    try {
      final proof = await widget.api.grantApproval(permission: widget.permission,
        username: _username.text.trim(), password: _password.text);
      if (mounted) Navigator.pop(context, proof);
    } on M1PosApiError {
      if (mounted) setState(() => _error = 'shiftApprovalFailed');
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
            decoration: InputDecoration(labelText: t('shiftManagerUsername'))),
          TextField(controller: _password, enabled: !_busy, obscureText: true,
            autocorrect: false, enableSuggestions: false,
            decoration: InputDecoration(labelText: t('shiftManagerPassword'))),
          if (_error != null) Text(t(_error!)),
        ])), actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(t('cancel'))),
        FilledButton(onPressed: _busy ? null : _approve, child: Text(t('paymentApproval'))),
      ]);
  }
}
