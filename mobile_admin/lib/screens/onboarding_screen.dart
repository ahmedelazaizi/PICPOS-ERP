import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart';
import 'package:picpos_ui/picpos_ui.dart';

import '../admin_session.dart';
import '../l10n/strings.dart';
import '../scan/camera_scan_view.dart';
import 'activation_code_field.dart';
import 'admin_header.dart';
import 'unpair_flow.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.session,
    required this.onPreview,
    this.initialError,
    this.scanner = scanWithCamera,
    this.now = DateTime.now,
  });
  final AdminSession session;
  final VoidCallback onPreview;
  final String? initialError;

  /// Camera QR reader; replaced in tests.
  final Future<String?> Function(BuildContext context, {bool qr}) scanner;

  /// Clock for the QR expiry check; replaced in tests.
  final DateTime Function() now;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _url = TextEditingController();
  final _code = TextEditingController();
  final _offer = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _activation = TextEditingController();
  bool _busy = false;
  String? _error;

  /// The phone holds an activation code (or its end was just reported): the
  /// name/password form stays hidden and the phone signs itself in.
  bool get _autoMode =>
      widget.session.paired &&
      (widget.session.hasActivationCredential ||
          widget.session.activationEnded);

  @override
  void initState() {
    super.initState();
    _username.text = widget.session.username ?? '';
    widget.session.addListener(_sessionChanged);
    if (_autoMode) {
      // One silent attempt, after this screen (behind the app lock) is shown;
      // the session ignores it when an attempt already happened.
      scheduleMicrotask(() {
        if (mounted) unawaited(widget.session.silentRelogin());
      });
    }
  }

  void _sessionChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.session.removeListener(_sessionChanged);
    for (final controller in [
      _url,
      _code,
      _offer,
      _username,
      _password,
      _activation,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// M-5: manual pairing gets its signing key from the cloud; show the key
  /// fingerprint so the user can compare it with the office computer first.
  Future<bool> _confirmKey(String fingerprint) async {
    if (!mounted) return false;
    final t = S.of(context);
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        key: const Key('admin.keyConfirm'),
        scrollable: true,
        title: Text(t('keyFingerprintTitle')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('keyFingerprintBody')),
            const SizedBox(height: PicPosSpacing.md),
            Directionality(
              textDirection: TextDirection.ltr,
              child: SelectableText(
                fingerprint,
                key: const Key('admin.keyFingerprint'),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('admin.keyReject'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            key: const Key('admin.keyAccept'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t('keyFingerprintMatches')),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _login() => widget.session.login(
    _username.text.trim(),
    _password.text,
  );

  /// The failure to show: an action's own, else the one found while restoring.
  String? _shownError(BuildContext context) =>
      _error ?? (widget.initialError == null ? null : S.errorText(context, widget.initialError!));

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on FormatException catch (error) {
      if (mounted) setState(() => _error = S.errorText(context, error.message));
    } on ApiError catch (error) {
      if (mounted) {
        setState(
          () => _error = S.errorText(
            context,
            error.code,
            retryAfter: error.retryAfter,
          ),
        );
      }
    } on Exception {
      if (mounted) setState(() => _error = S.errorText(context, 'unknown_error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Pairs with [offer]; a code typed into «رمز التفعيل» joins an offer that
  /// does not carry its own (the QR's ct wins). A wrong code stops here.
  Future<void> _pair(PairingOffer offer) async {
    var chosen = offer;
    final typed = _activation.text.trim();
    if (offer.act == null && typed.isNotEmpty) {
      final String canonical;
      try {
        canonical = canonicalActivationCode(typed);
      } on ActivationCodeException {
        throw const FormatException('invalid_activation_code');
      }
      chosen = PairingOffer(
        cloudUrl: offer.cloudUrl,
        code: offer.code,
        desktopSigningKey: offer.desktopSigningKey,
        company: offer.company,
        bind: offer.bind,
        act: canonical,
      );
    }
    await widget.session.pair(chosen, confirmKey: _confirmKey);
    _activation.clear();
  }

  /// The signed-in-by-itself state: progress, the end of the activation, or a
  /// retry after a failure that deleted nothing. No name/password form.
  Widget _autoSignIn(BuildContext context) {
    final t = S.of(context);
    final session = widget.session;
    final ended = session.activationEnded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('boundToUser', {
            'user':
                session.displayName ?? session.username ?? t('unknownUser'),
          }),
        ),
        const SizedBox(height: PicPosSpacing.md),
        if (session.silentSignInBusy) ...[
          Text(t('activationSigningIn'), key: const Key('admin.activationBusy')),
          const SizedBox(height: PicPosSpacing.sm),
          const LinearProgressIndicator(),
        ] else if (ended)
          Text(
            t('activationEnded'),
            key: const Key('admin.activationEnded'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          )
        else ...[
          Text(
            t('activationRetryLater'),
            key: const Key('admin.activationRetryLater'),
          ),
          const SizedBox(height: PicPosSpacing.md),
          FilledButton(
            key: const Key('admin.activationRetry'),
            style: _primary,
            onPressed: () => unawaited(
              session.silentRelogin(userInitiated: true),
            ),
            child: Text(t('scanRetry')),
          ),
        ],
        TextButton(
          key: const Key('admin.unpair'),
          onPressed: _busy || session.silentSignInBusy
              ? null
              : () => confirmUnpair(context, session),
          child: Text(t('unpairDevice')),
        ),
      ],
    );
  }

  /// Scan the QR of «ربط جوال» on the desktop. The QR is checked for the
  /// right app (Admin), https and expiry before anything is sent; it carries
  /// the desktop signing key, which is pinned (no key confirmation needed).
  Future<void> _scan() async {
    String? scanned;
    try {
      scanned = await widget.scanner(context, qr: true);
    } on CameraUnavailableException catch (e) {
      // No camera / permission denied: say so, manual entry stays below.
      if (mounted) {
        setState(() => _error = S.errorText(context, e.permissionDenied ? 'camera_denied' : 'camera_unavailable'));
      }
      return;
    }
    final raw = scanned;
    if (raw == null || !mounted) return;
    await _run(() {
      final qr = CloudPairingQr.parse(raw, expected: CloudPairingKind.admin, now: widget.now());
      return widget.session.pair(qr.toOffer(), confirmKey: _confirmKey);
    });
  }

  /// Full-width, 56 dp: the one main action of the form.
  static final _primary = FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(PicPosTargets.primary),
  );

  @override
  Widget build(BuildContext context) {
    final t = S.of(context);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminHeader(
              title: t('pairTitle'),
              subtitle: t('pairSub'),
              icon: Icons.qr_code_2,
            ),
            if (LabTls.isActive(releaseBuild: kReleaseMode))
              Padding(
                padding: const EdgeInsets.only(top: PicPosSpacing.xs),
                child: Center(
                  child: Text(
                    t('labTlsPinActive'),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(
                  MediaQuery.sizeOf(context).width < PicPosBreakpoints.medium
                      ? PicPosSpacing.md
                      : PicPosSpacing.lg,
                ),
                children: [
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PicPosBlock(
                            title: widget.session.paired
                                ? t('signIn')
                                : t('manualEntry'),
                            child: _autoMode
                                ? _autoSignIn(context)
                                : widget.session.paired
                                ? Column(
                                    children: [
                                      Text(
                                        t('boundToUser', {
                                          'user':
                                              widget.session.displayName ??
                                              widget.session.username ??
                                              t('unknownUser'),
                                        }),
                                      ),
                                      const SizedBox(height: PicPosSpacing.md),
                                      TextField(
                                        key: const Key('admin.username'),
                                        controller: _username,
                                        textDirection: TextDirection.ltr,
                                        keyboardType:
                                            TextInputType.visiblePassword,
                                        textCapitalization:
                                            TextCapitalization.none,
                                        autocorrect: false,
                                        enableSuggestions: false,
                                        decoration: InputDecoration(
                                          labelText: t('username'),
                                        ),
                                      ),
                                      const SizedBox(height: PicPosSpacing.md),
                                      TextField(
                                        key: const Key('admin.password'),
                                        controller: _password,
                                        obscureText: true,
                                        keyboardType:
                                            TextInputType.visiblePassword,
                                        textDirection: TextDirection.ltr,
                                        autocorrect: false,
                                        enableSuggestions: false,
                                        decoration: InputDecoration(
                                          labelText: t('mobilePassword'),
                                        ),
                                      ),

                                      const SizedBox(height: PicPosSpacing.md),
                                      FilledButton(
                                        key: const Key('admin.login'),
                                        style: _primary,
                                        onPressed: _busy
                                            ? null
                                            : () => _run(_login),
                                        child: Text(t('signIn')),
                                      ),
                                      TextButton(
                                        key: const Key('admin.unpair'),
                                        onPressed: _busy
                                            ? null
                                            : () => confirmUnpair(
                                                context,
                                                widget.session,
                                              ),
                                        child: Text(t('unpairDevice')),
                                      ),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      FilledButton.icon(
                                        key: const Key('admin.scan'),
                                        style: _primary,
                                        onPressed: _busy ? null : _scan,
                                        icon: const Icon(Icons.qr_code_scanner),
                                        label: Text(t('scanQr')),
                                      ),
                                      const SizedBox(height: PicPosSpacing.md),
                                      TextField(
                                        key: const Key('admin.url'),
                                        controller: _url,
                                        keyboardType: TextInputType.url,
                                        textDirection: TextDirection.ltr,
                                        autocorrect: false,
                                        decoration: InputDecoration(
                                          labelText: t('serverUrl'),
                                          hintText: 'https:',
                                        ),
                                      ),
                                      const SizedBox(height: PicPosSpacing.md),
                                      TextField(
                                        key: const Key('admin.code'),
                                        controller: _code,
                                        textDirection: TextDirection.ltr,
                                        textCapitalization:
                                            TextCapitalization.characters,
                                        autocorrect: false,
                                        decoration: InputDecoration(
                                          labelText: t('pairingCode'),
                                        ),
                                      ),
                                      const SizedBox(height: PicPosSpacing.md),
                                      ActivationCodeField(
                                        controller: _activation,
                                      ),
                                      const SizedBox(height: PicPosSpacing.md),
                                      TextField(
                                        key: const Key('admin.offer'),
                                        controller: _offer,
                                        maxLines: 2,
                                        textDirection: TextDirection.ltr,
                                        decoration: InputDecoration(
                                          labelText: t('pasteOffer'),
                                        ),
                                      ),
                                      const SizedBox(height: PicPosSpacing.md),
                                      FilledButton(
                                        key: const Key('admin.pair'),
                                        style: _primary,
                                        onPressed: _busy
                                            ? null
                                            : () => _run(() {
                                                final offer =
                                                    _offer.text
                                                        .trim()
                                                        .isNotEmpty
                                                    ? PairingOffer.fromQr(
                                                        _offer.text.trim(),
                                                      )
                                                    : PairingOffer.manual(
                                                        url: _url.text,
                                                        code: _code.text,
                                                      );
                                                return _pair(offer);
                                              }),
                                        child: Text(t('pair')),
                                      ),
                                    ],
                                  ),
                          ),
                          if (_busy) const LinearProgressIndicator(),
                          if (_shownError(context) case final problem?)
                            Padding(
                              padding: const EdgeInsets.only(
                                top: PicPosSpacing.sm,
                              ),
                              child: Text(
                                '${t('requestFailed')}: $problem',
                                key: const Key('admin.error'),
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                          const SizedBox(height: PicPosSpacing.md),
                          if (!widget.session.paired)
                            TextButton.icon(
                              key: const Key('onboarding.preview'),
                              onPressed: widget.onPreview,
                              icon: const Icon(Icons.visibility_outlined),
                              label: Text(t('previewApp')),
                            ),
                          const Center(child: PicPosLanguageThemeControls()),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
