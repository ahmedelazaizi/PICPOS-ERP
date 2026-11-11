import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';

import '../l10n/strings.dart';

Future<String?> showShiftVarianceApproval(
  BuildContext context,
  M1PosApiClient api,
) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _ShiftVarianceApprovalDialog(api: api),
);

class _ShiftVarianceApprovalDialog extends StatefulWidget {
  const _ShiftVarianceApprovalDialog({required this.api});
  final M1PosApiClient api;

  @override
  State<_ShiftVarianceApprovalDialog> createState() =>
      _ShiftVarianceApprovalDialogState();
}

class _ShiftVarianceApprovalDialogState
    extends State<_ShiftVarianceApprovalDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _card = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _card.dispose();
    super.dispose();
  }

  Future<void> _approve() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final card = _card.text.trim();
      final proof = await widget.api.grantShiftVarianceApproval(
        username: card.isEmpty ? _username.text.trim() : null,
        password: card.isEmpty ? _password.text : null,
        cardCode: card.isEmpty ? null : card,
      );
      if (mounted) Navigator.of(context).pop(proof);
    } on M1PosApiError catch (error) {
      if (mounted) setState(() => _error = error.code);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(t('shiftApprovalRequired')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(t('shiftApprovalHelp')),
              TextField(
                controller: _username,
                enabled: !_busy,
                decoration: InputDecoration(
                  labelText: t('shiftManagerUsername'),
                ),
              ),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: t('shiftManagerPassword'),
                ),
              ),
              TextField(
                controller: _card,
                enabled: !_busy,
                obscureText: true,
                decoration: InputDecoration(labelText: t('shiftManagerCard')),
              ),
              if (_error != null) Text(t('shiftApprovalFailed')),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(t('cancel')),
          ),
          FilledButton(
            onPressed: _busy ? null : _approve,
            child: Text(t('shiftApprove')),
          ),
        ],
      ),
    );
  }
}
