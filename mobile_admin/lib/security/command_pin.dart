import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show ApiError, ApiErrorKind, normalizeCredential;
import 'package:picpos_ui/picpos_ui.dart' show Tr;

import '../admin_session.dart';
import '../l10n/strings.dart';

/// Text for a failed [PinCheckResult] (never called for `ok`).
String pinFailureText(Tr t, PinCheckResult r) {
  final seconds = ((r.lockRemaining?.inMilliseconds ?? 0) / 1000).ceil();
  return switch (r.outcome) {
    PinOutcome.wiped => t('pinWiped'),
    PinOutcome.locked => t('pinLocked', {
      'seconds': seconds,
      'n': r.attemptsBeforeWipe,
    }),
    PinOutcome.wrong when r.lockRemaining != null => t('pinWrongLocked', {
      'seconds': seconds,
      'n': r.attemptsBeforeWipe,
    }),
    PinOutcome.wrong => t('pinWrongBeforeLock', {'n': r.attemptsBeforeLock}),
    PinOutcome.ok => '',
  };
}

/// Which error text a failed PIN change shows. A wrong password says so; a
/// locked account, a rate limit and a user without app access say *that*; any
/// other refusal of the session reads as an expired session — never all as
/// "wrong password".
String changeFailureKey(ApiError error) {
  switch (error.code) {
    case 'invalid_credentials':
    case 'user_locked':
    case 'too_many_attempts':
    case 'mobile_access_denied':
      return error.code;
  }
  return switch (error.kind) {
    ApiErrorKind.unauthorized || ApiErrorKind.forbidden => 'sessionExpired',
    _ => 'approvalNetworkError',
  };
}

/// Ensures a correct PIN was entered in the last 5 minutes. A fresh window is
/// returned as true with no prompt; otherwise a PIN dialog is shown, even if
/// the app is already unlocked (the app-lock gate does not open this window).
/// False means cancelled, or the device was wiped by too many wrong tries.
Future<bool> requireCommandPin(BuildContext context, AdminSession session) async {
  if (session.commandPinWindow.isOpen) return true;
  final granted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CommandPinDialog(session: session),
  );
  return granted == true;
}

/// Opens the "change your PIN" dialog directly (the gentle weak-PIN notice
/// at app open). True when a command-grade PIN was saved.
Future<bool> showChangeCommandPin(
  BuildContext context,
  AdminSession session,
) async {
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CommandPinDialog(session: session, startChanging: true),
  );
  return saved == true;
}

class _CommandPinDialog extends StatefulWidget {
  const _CommandPinDialog({required this.session, this.startChanging = false});
  final AdminSession session;
  final bool startChanging;

  @override
  State<_CommandPinDialog> createState() => _CommandPinDialogState();
}

class _CommandPinDialogState extends State<_CommandPinDialog> {
  final _pin = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  late bool _changing = widget.startChanging;
  String? _error;
  Duration? _retryAfter;

  @override
  void dispose() {
    _pin.dispose();
    _next.dispose();
    _confirm.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    final t = S.of(context);
    final result = await widget.session.checkPin(_pin.text);
    if (!mounted) return;
    if (result.outcome == PinOutcome.wiped) {
      Navigator.of(context).pop(false);
      return;
    }
    if (!result.ok) {
      setState(() {
        _busy = false;
        _error = pinFailureText(t, result);
        _pin.clear();
      });
      return;
    }
    if (!await widget.session.localPinMeetsCommandPolicy()) {
      if (mounted) {
        setState(() {
          _busy = false;
          _changing = true;
          _error = null;
        });
      }
      return;
    }
    if (!mounted) return;
    widget.session.commandPinWindow.open();
    Navigator.of(context).pop(true);
  }

  Future<void> _change() async {
    final next = normalizeCredential(_next.text);
    if (next != normalizeCredential(_confirm.text)) {
      setState(() => _error = 'app_pin_mismatch');
      return;
    }
    // The old lock PIN is weak, so it proves nothing by itself (review N1):
    // a mobile-password sign-in made in the last [kRecentLoginWindow] is the
    // second proof; after that the password is asked for (D29).
    final askPassword = !widget.session.recentLogin.isOpen;
    if (askPassword && _password.text.isEmpty) {
      setState(() => _error = 'password_required');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _retryAfter = null;
    });
    try {
      await widget.session.upgradeCommandPin(
        cloudPassword: askPassword ? _password.text : null,
        newPin: next,
      );
    } on FormatException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
      return;
    } on StateError catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          // The window closed while the dialog was open: the rebuild shows the
          // password field.
          _error = error.message == 'password_required'
              ? 'password_required'
              : 'sessionExpired';
        });
      }
      return;
    } on ApiError catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = changeFailureKey(error);
          _retryAfter = error.retryAfter;
        });
      }
      return;
    }
    if (!mounted) return;
    widget.session.commandPinWindow.open();
    Navigator.of(context).pop(true);
  }

  /// The mobile password is typed exactly as on the sign-in screen.
  Widget _passwordField(String label) => TextField(
    key: const Key('admin.commandPinPassword'),
    controller: _password,
    obscureText: true,
    keyboardType: TextInputType.visiblePassword,
    textDirection: TextDirection.ltr,
    autocorrect: false,
    enableSuggestions: false,
    decoration: InputDecoration(labelText: label),
  );

  Widget _field(String key, TextEditingController c, String label, {bool submit = false}) =>
      TextField(
        key: Key(key),
        controller: c,
        obscureText: true,
        autofocus: key == 'admin.commandPin' || key == 'admin.commandPinNew',
        keyboardType: TextInputType.number,
        textDirection: TextDirection.ltr,
        maxLength: 6,
        decoration: InputDecoration(labelText: label),
        onSubmitted: submit ? (_) => _busy ? null : _submit() : null,
      );

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final needPassword = !widget.session.recentLogin.isOpen;
    return AlertDialog(
      title: Text(t(_changing ? 'commandPinChangeTitle' : 'commandPinTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              t(
                !_changing
                    ? 'commandPinBody'
                    : needPassword
                    ? 'commandPinChangeBody'
                    : 'commandPinChangeBodyRecent',
              ),
            ),
            const SizedBox(height: 12),
            if (_changing) ...[
              _field('admin.commandPinNew', _next, t('newAppPin')),
              _field('admin.commandPinNewConfirm', _confirm, t('confirmAppPin')),
              if (needPassword) _passwordField(t('mobilePassword')),
            ] else
              _field('admin.commandPin', _pin, t('appPin'), submit: true),
            if (_error != null)
              Text(
                S.errorText(context, _error!, retryAfter: _retryAfter),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('admin.commandPinCancel'),
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: Key(_changing ? 'admin.commandPinChange' : 'admin.commandPinSubmit'),
          onPressed: _busy ? null : (_changing ? _change : _submit),
          child: Text(t(_changing ? 'commandPinSave' : 'commandPinConfirm')),
        ),
      ],
    );
  }
}
