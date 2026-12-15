import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:picpos_api_client/picpos_api_client.dart' show ConnectionCode;
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/widgets/app_toast.dart';
import '../../../services/api/lan_pairing_service.dart';

/// "Show connection code" of the pairing dialog (CON-D, plan D12).
///
/// The single text a phone without a camera pastes instead of typing the
/// address, the one-time code and the certificate fingerprint. It is derived
/// from the SAME offer the dialog already shows (its one-time code, the
/// server fingerprint and the `serverHost` / `port` chosen when the offer was
/// issued): no new secret is created and nothing is stored or logged. It stays
/// hidden until the operator asks for it. When a new device pairs the panel
/// says so (and the spent code disappears); when the offer expires it asks for
/// a new one.
class ConnectionCodePanel extends StatefulWidget {
  const ConnectionCodePanel({
    super.key,
    required this.offer,
    this.service,
    this.now,
    this.pollInterval = const Duration(seconds: 3),
  });

  final PairingOffer offer;

  /// Polled for a newly paired device; null = no live status.
  final LanPairingService? service;

  /// Test clock.
  final DateTime Function()? now;
  final Duration pollInterval;

  /// The connection code of [offer], or null when it carries no numeric
  /// (IPv4) address, no fingerprint or no usable code. [hostNotNumeric] is
  /// true when only the address is the problem (a host name).
  static ({String? code, bool hostNotNumeric}) codeOf(PairingOffer offer) {
    try {
      final json = jsonDecode(offer.qrPayload);
      if (json is! Map) return (code: null, hostNotNumeric: false);
      final host = '${json['serverHost'] ?? ''}'.trim();
      final port = json['port'] is int ? json['port'] as int : int.tryParse('${json['port']}');
      final fp = json['serverFingerprint'];
      if (host.isEmpty || port == null || fp is! String || fp.isEmpty) return (code: null, hostNotNumeric: false);
      if (!RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host)) return (code: null, hostNotNumeric: true);
      final code = ConnectionCode.forOffer(pairingCode: offer.code, fingerprintHex: fp, host: host, port: port);
      return (code: code.encode(), hostNotNumeric: false);
    } on FormatException {
      return (code: null, hostNotNumeric: false);
    } on ArgumentError {
      return (code: null, hostNotNumeric: false);
    }
  }

  @override
  State<ConnectionCodePanel> createState() => _ConnectionCodePanelState();
}

class _ConnectionCodePanelState extends State<ConnectionCodePanel> {
  Timer? _timer;
  bool _revealed = false;
  bool _tickBusy = false;
  Map<String, DateTime?>? _baseline;
  String? _linkedName;

  DateTime _now() => (widget.now ?? DateTime.now)();
  bool get _expired => !_now().isBefore(widget.offer.expiresAt);

  @override
  void initState() {
    super.initState();
    unawaited(_snapshotBaseline());
    _timer = Timer.periodic(widget.pollInterval, (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<Map<String, DateTime?>> _pairedNow() async {
    final devices = await widget.service!.listDevices();
    return {
      for (final d in devices)
        if (!d.revoked) d.deviceId: d.pairedAt,
    };
  }

  Future<void> _snapshotBaseline() async {
    if (widget.service == null) return;
    try {
      final seen = await _pairedNow();
      _baseline ??= seen;
    } on Object {
      _baseline ??= const {};
    }
  }

  /// A device that was not paired when the dialog opened (or paired again
  /// since) means the one-time code was used.
  Future<void> _tick() async {
    if (!mounted) return;
    if (_expired || _linkedName != null) {
      setState(() => _revealed = false);
      _timer?.cancel();
      return;
    }
    final service = widget.service;
    if (service == null || _tickBusy) return;
    _tickBusy = true;
    try {
      final base = _baseline;
      if (base == null) return;
      final devices = await service.listDevices();
      for (final d in devices) {
        if (d.revoked) continue;
        if (!base.containsKey(d.deviceId) || base[d.deviceId] != d.pairedAt) {
          if (mounted) setState(() => _linkedName = d.name.isEmpty ? d.deviceId : d.name);
          return;
        }
      }
    } on Object {
      // The status is a convenience: a failed poll just tries again.
    } finally {
      _tickBusy = false;
    }
  }

  Future<void> _copy(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) AppToast.show(context, tr('تم نسخ رمز الاتصال'));
  }

  @override
  Widget build(BuildContext context) {
    if (_linkedName != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          key: const Key('connection_code.linked'),
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.check_circle, color: Colors.green),
            const SizedBox(width: 8),
            Flexible(child: Text('${tr('تم الربط')}: $_linkedName', style: const TextStyle(fontWeight: FontWeight.bold))),
          ],
        ),
      );
    }
    if (_expired) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(tr('أصدر رمزاً جديداً'), key: const Key('connection_code.expired'), textAlign: TextAlign.center),
      );
    }
    final derived = ConnectionCodePanel.codeOf(widget.offer);
    final code = derived.code;
    if (code == null) {
      if (!derived.hostNotNumeric) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          tr('تعذّر إنشاء رمز اتصال لأن عنوان المكتب ليس رقمياً (IPv4). استعمل مسح QR.'),
          key: const Key('connection_code.unavailable'),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_revealed) ...[
            Text(tr('الكاميرا لا تعمل؟ اعرض رمز الاتصال والصقه في الهاتف.'), textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('connection_code.show'),
              onPressed: () => setState(() => _revealed = true),
              icon: const Icon(Icons.visibility_outlined),
              label: Text(tr('اعرض رمز الاتصال')),
            ),
          ] else ...[
            Text(tr('رمز الاتصال'), style: const TextStyle(fontWeight: FontWeight.bold), textAlign: TextAlign.center),
            const SizedBox(height: 4),
            SelectableText(
              code,
              key: const Key('connection_code.text'),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, fontFamily: 'monospace', fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              tr('لا تصوّر هذه الشاشة ولا ترسلها. الرمز صالح لمرة واحدة.'),
              style: const TextStyle(fontSize: 11),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FilledButton.icon(
                  key: const Key('connection_code.copy'),
                  onPressed: () => _copy(code),
                  icon: const Icon(Icons.copy),
                  label: Text(tr('نسخ')),
                ),
                const SizedBox(width: 8),
                TextButton(
                  key: const Key('connection_code.hide'),
                  onPressed: () => setState(() => _revealed = false),
                  child: Text(tr('أخفِ رمز الاتصال')),
                ),
              ],
            ),
          ],
          if (widget.service != null) ...[
            const SizedBox(height: 8),
            Text(tr('بانتظار اقتران الهاتف…'), key: const Key('connection_code.waiting'), textAlign: TextAlign.center),
          ],
        ],
      ),
    );
  }
}