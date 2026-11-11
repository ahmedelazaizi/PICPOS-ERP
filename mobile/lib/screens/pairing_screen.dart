import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:picpos_api_client/picpos_api_client.dart'
    show CameraUnavailableException, CloudPairingKind, CloudPairingQr, LabTls;

import '../l10n/strings.dart';
import 'common.dart';
import 'pairing_scan_view.dart';

/// Pairs this phone with the company cloud for ONE rep: scan the QR the desktop
/// shows for the rep app («إصدار رمز اقتران»), or type the cloud address and the
/// one-time code. A QR for another app, an expired one and a cloud address
/// without TLS are refused with a plain message before anything is sent.
/// (The cloud is reached over a public-CA https URL, so there is no
/// certificate fingerprint to pin here, unlike the LAN apps.)
class PairingScreen extends StatefulWidget {
  const PairingScreen({super.key, this.scanner = scanPairingQr, this.now = DateTime.now});

  /// Camera QR reader; replaced in tests.
  final Future<String?> Function(BuildContext context) scanner;

  /// Clock for the QR expiry check; replaced in tests.
  final DateTime Function() now;

  @override
  State<PairingScreen> createState() => _PairingScreenState();
}

class _PairingScreenState extends State<PairingScreen> {
  final _url = TextEditingController(text: 'http://10.0.2.2:18080');
  final _code = TextEditingController();
  bool _busy = false;
  String? _error; // a strings key

  Future<void> _pairWith(String url, String code) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppScope.of(context).pair(url, code);
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Parses a whole QR text (scanned or pasted); a refusal is shown inline.
  Future<void> _pairFromQr(String raw) async {
    final CloudPairingQr qr;
    try {
      qr = CloudPairingQr.parse(raw, expected: CloudPairingKind.rep, now: widget.now());
    } on FormatException catch (e) {
      setState(() => _error = switch (e.message) {
            'wrong_kind' => 'pairQrWrongKind',
            'not_https' => 'pairQrNoTls',
            'expired' => 'pairingCodeExpired',
            _ => 'pairQrInvalid',
          });
      return;
    }
    await _pairWith(qr.cloudUrl.toString(), qr.code);
  }

  Future<void> _scan() async {
    String? scanned;
    try {
      scanned = await widget.scanner(context);
    } on CameraUnavailableException catch (e) {
      // No camera / permission denied: say so, manual entry stays below.
      if (mounted) setState(() => _error = e.permissionDenied ? 'pairCameraDenied' : 'pairCameraUnavailable');
      return;
    }
    final raw = scanned;
    if (raw == null || !mounted) return;
    await _pairFromQr(raw);
  }

  Future<void> _pair() {
    final typed = _url.text.trim();
    // A pasted whole QR text is accepted in the address field.
    if (typed.startsWith('{')) return _pairFromQr(typed);
    return _pairWith(_url.text, _code.text);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('pairTitle'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (LabTls.isActive(releaseBuild: kReleaseMode))
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Center(
                  child: Text(
                    'LAB TLS PIN ACTIVE',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            Text(s.t('pairStepsHint')),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const Key('pair.scan'),
              onPressed: _busy ? null : _scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(s.t('scanQr')),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(s.t(_error!), key: const Key('pair.error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 16),
            Text(s.t('pairManualEntry'), style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            TextField(
              key: const Key('pair.url'),
              controller: _url,
              keyboardType: TextInputType.url,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: s.t('serverUrl')),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('pairingCode'),
              controller: _code,
              textCapitalization: TextCapitalization.characters,
              textDirection: TextDirection.ltr,
              maxLength: 8,
              decoration: InputDecoration(labelText: s.t('pairingCode')),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy ? null : _pair,
              child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(s.t('pair')),
            ),
          ],
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _pin = TextEditingController();
  bool _busy = false;

  Future<void> _login() async {
    setState(() => _busy = true);
    try {
      await AppScope.of(context).login(_pin.text);
    } catch (e) {
      if (mounted) showFailure(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final c = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('loginTitle'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (c.repName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(c.repName, style: Theme.of(context).textTheme.headlineSmall),
              ),
            TextField(
              key: const Key('pin'),
              controller: _pin,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: s.t('pin')),
              onSubmitted: (_) => _login(),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _login, child: Text(s.t('login'))),
          ],
        ),
      ),
    );
  }
}
