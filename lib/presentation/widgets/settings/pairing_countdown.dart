import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

/// `mm:ss` of the time left on a pairing code, rounded UP to whole seconds
/// (a code with 9 min 59.2 s left reads `10:00`, never «9 minutes»). Never
/// negative.
String formatPairingCountdown(Duration remaining) {
  final totalMs = remaining.inMilliseconds;
  if (totalMs <= 0) return '00:00';
  final seconds = (totalMs + 999) ~/ 1000;
  final minutes = seconds ~/ 60;
  final rest = seconds % 60;
  return '${minutes.toString().padLeft(2, '0')}:${rest.toString().padLeft(2, '0')}';
}

/// Validity label + live countdown of a pairing code. The code only gates NEW
/// pairing: a phone that already paired stays paired when it expires.
class PairingCountdown extends StatefulWidget {
  const PairingCountdown({super.key, required this.expiresAt, this.now});

  final DateTime expiresAt;

  /// Test clock.
  final DateTime Function()? now;

  @override
  State<PairingCountdown> createState() => _PairingCountdownState();
}

class _PairingCountdownState extends State<PairingCountdown> {
  Timer? _timer;

  DateTime _now() => (widget.now ?? DateTime.now)();

  Duration get _remaining => widget.expiresAt.difference(_now());

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      if (_remaining <= Duration.zero) _timer?.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expired = _remaining <= Duration.zero;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          tr('صالح لمدة ١٠ دقائق — الرمز يُستعمل مرة واحدة، وبعد الاقتران يبقى الهاتف مقترناً حتى لو انتهى هذا الرمز'),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          expired
              ? tr('انتهى الرمز — أنشئ رمزاً جديداً. الأجهزة المقترنة لا تتأثر.')
              : tr('يتبقى {p0}', {'p0': formatPairingCountdown(_remaining)}),
          key: const Key('pairing.countdown'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: expired ? Theme.of(context).colorScheme.error : null,
          ),
        ),
      ],
    );
  }
}
