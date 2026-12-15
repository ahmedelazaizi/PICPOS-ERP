import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import 'admin_session.dart';
import 'l10n/strings.dart';
import 'screens/admin_header.dart';
import 'security/command_pin.dart';
import 'security/pin_policy.dart';

export 'security/command_pin.dart' show requireCommandPin;

const kAdminIdleLockDuration = Duration(minutes: 5);

/// The one main action of a lock screen: full width, 56 dp.
final _lockPrimary = FilledButton.styleFrom(
  minimumSize: const Size.fromHeight(PicPosTargets.primary),
);

/// Keeps the authenticated shell behind the local PIN without touching the
/// server session. The PIN verifier is stored by [AdminSession] in [SecretStore].
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.session,
    required this.child,
    this.idleDuration = kAdminIdleLockDuration,
    DateTime Function()? now,
  }) : _now = now;

  final AdminSession session;
  final Widget child;
  final Duration idleDuration;
  final DateTime Function()? _now;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

enum _LockPhase { checking, setup, locked, unlocked }

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late final DateTime Function() _now = widget._now ?? DateTime.now;
  _LockPhase _phase = _LockPhase.checking;
  Timer? _idleTimer;
  bool _backgrounded = false;
  String? _error;
  DateTime? _lastActivity;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    final configured = await widget.session.hasLocalPin();
    if (!mounted) return;
    if (configured) {
      _lock();
    } else {
      setState(() => _phase = _LockPhase.setup);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idleTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _backgrounded = true;
      widget.session.commandPinWindow.close();
    } else if (state == AppLifecycleState.resumed && _backgrounded) {
      _backgrounded = false;
      if (_phase == _LockPhase.unlocked) _lock();
    }
  }

  void _lock() {
    _idleTimer?.cancel();
    widget.session.commandPinWindow.close();
    if (!mounted) return;
    setState(() {
      _phase = _LockPhase.locked;
      _error = null;
    });
  }

  void _markActivity() {
    if (_phase != _LockPhase.unlocked) return;
    _lastActivity = _now();
    final activityAt = _lastActivity;
    _idleTimer?.cancel();
    _idleTimer = Timer(widget.idleDuration, () {
      if (mounted &&
          _phase == _LockPhase.unlocked &&
          _lastActivity == activityAt) {
        _lock();
      }
    });
  }

  void _unlock() {
    _idleTimer?.cancel();
    setState(() {
      _phase = _LockPhase.unlocked;
      _error = null;
    });
    _markActivity();
    unawaited(_noticeWeakPin());
  }

  bool _weakNoticeShown = false;

  /// D27: a phone that still holds a weak PIN from an older version gets one
  /// gentle, non-blocking notice per app run. Nothing is wiped or blocked.
  Future<void> _noticeWeakPin() async {
    if (_weakNoticeShown || !widget.session.localPinConfigured) return;
    if (await widget.session.localPinMeetsCommandPolicy()) return;
    if (!mounted || _weakNoticeShown) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    _weakNoticeShown = true;
    final t = S.of(context);
    messenger.showSnackBar(
      SnackBar(
        key: const Key('admin.weakPinNotice'),
        duration: const Duration(seconds: 15),
        content: Text(t('weakPinNotice')),
        action: SnackBarAction(
          key: const Key('admin.weakPinNoticeAction'),
          label: t('weakPinNoticeAction'),
          onPressed: () => showChangeCommandPin(context, widget.session),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return switch (_phase) {
      _LockPhase.checking => const Center(child: CircularProgressIndicator()),
      _LockPhase.setup => _PinSetup(
        onSave: (pin, confirmation) async {
          final first = normalizeCredential(pin);
          final second = normalizeCredential(confirmation);
          if (first != second) {
            setState(() => _error = 'app_pin_mismatch');
            return;
          }
          try {
            await widget.session.setLocalPin(first);
            if (mounted) _unlock();
          } on FormatException catch (error) {
            if (mounted) setState(() => _error = error.message);
          }
        },
        error: _error,
      ),
      _LockPhase.locked => _PinUnlock(
        onUnlock: (pin) async {
          final t = S.of(context);
          final result = await widget.session.checkPin(pin);
          if (!mounted) return;
          if (result.ok) {
            _unlock();
          } else {
            setState(() => _error = pinFailureText(t, result));
          }
        },
        error: _error,
      ),
      _LockPhase.unlocked => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _markActivity(),
        child: widget.child,
      ),
    };
  }
}

class _PinSetup extends StatefulWidget {
  const _PinSetup({required this.onSave, this.error});
  final Future<void> Function(String pin, String confirmation) onSave;
  final String? error;

  @override
  State<_PinSetup> createState() => _PinSetupState();
}

class _PinSetupState extends State<_PinSetup> {
  final _pin = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _pin.addListener(_onTyped);
  }

  void _onTyped() => setState(() {});

  @override
  void dispose() {
    _pin.removeListener(_onTyped);
    _pin.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await widget.onSave(_pin.text, _confirmation.text);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return _PinSurface(
      title: t('appPinSetupTitle'),
      body: t('appPinSetupBody'),
      error: widget.error == null ? null : S.errorText(context, widget.error!),
      children: [
        Text(t('appPinRule'), key: const Key('admin.appPinRule')),
        TextField(
          key: const Key('admin.appPinSetup'),
          controller: _pin,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: InputDecoration(labelText: t('appPin')),
        ),
        _PinHint(
          draft: assessPinDraft(normalizeCredential(_pin.text)),
          length: normalizeCredential(_pin.text).length,
        ),
        TextField(
          key: const Key('admin.appPinConfirm'),
          controller: _confirmation,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: InputDecoration(labelText: t('confirmAppPin')),
        ),
        FilledButton(
          key: const Key('admin.appPinSave'),
          style: _lockPrimary,
          onPressed: _busy ? null : _save,
          child: Text(t('saveAppPin')),
        ),
      ],
    );
  }
}

/// Live line under the new-PIN field: what is still missing, or "good".
/// It reads only the shape of the draft and never keeps or prints it.
class _PinHint extends StatelessWidget {
  const _PinHint({required this.draft, required this.length});
  final PinDraft draft;
  final int length;

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final text = switch (draft) {
      PinDraft.empty => t('pinHintEmpty'),
      PinDraft.tooShort => t('pinHintTooShort', {'n': length}),
      PinDraft.notDigits => t('pinHintNotDigits'),
      PinDraft.trivial => t('pinHintTrivial'),
      PinDraft.ok => t('pinHintOk'),
    };
    return Text(
      text,
      key: Key('admin.appPinHint.${draft.name}'),
      style: TextStyle(
        color: switch (draft) {
          PinDraft.ok => scheme.primary,
          PinDraft.trivial || PinDraft.notDigits => scheme.error,
          _ => scheme.onSurfaceVariant,
        },
      ),
    );
  }
}

class _PinUnlock extends StatefulWidget {
  const _PinUnlock({required this.onUnlock, this.error});
  final Future<void> Function(String pin) onUnlock;
  final String? error;

  @override
  State<_PinUnlock> createState() => _PinUnlockState();
}

class _PinUnlockState extends State<_PinUnlock> {
  final _pin = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() => _busy = true);
    await widget.onUnlock(_pin.text);
    if (mounted) {
      _pin.clear();
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return _PinSurface(
      title: t('appPinLockedTitle'),
      body: t('appPinLockedBody'),
      error: widget.error == null ? null : S.errorText(context, widget.error!),
      children: [
        TextField(
          key: const Key('admin.appPinUnlock'),
          controller: _pin,
          obscureText: true,
          keyboardType: TextInputType.number,
          maxLength: 6,
          decoration: InputDecoration(labelText: t('appPin')),
          onSubmitted: (_) => _busy ? null : _unlock(),
        ),
        FilledButton(
          key: const Key('admin.appPinUnlockSubmit'),
          style: _lockPrimary,
          onPressed: _busy ? null : _unlock,
          child: Text(t('unlockApp')),
        ),
      ],
    );
  }
}

class _PinSurface extends StatelessWidget {
  const _PinSurface({
    required this.title,
    required this.body,
    required this.children,
    this.error,
  });
  final String title;
  final String body;
  final List<Widget> children;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminHeader(title: title, icon: Icons.lock_outline),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: ListView(
                    padding: const EdgeInsets.all(PicPosSpacing.lg),
                    shrinkWrap: true,
                    children: [
                      Text(body),
                      const SizedBox(height: PicPosSpacing.lg),
                      ...children.expand(
                        (child) => [
                          child,
                          const SizedBox(height: PicPosSpacing.md),
                        ],
                      ),
                      if (error != null)
                        Text(
                          error!,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
