import 'dart:async';

import 'package:flutter/material.dart';
import 'package:picpos_erp/core/design_system/type_scale.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../core/theme/app_colors.dart';

/// How often the open admin-phone screens re-read the phones list.
const Duration adminDevicesRefreshInterval = Duration(seconds: 5);

/// Live line inside the «ربط جوال» dialog: it re-reads the admin phones every
/// few seconds and, the moment a phone that was not in [knownIds] appears,
/// names it and says whether this desktop already trusts it. The timer stops
/// when the dialog closes.
class AdminPairLiveStatus extends StatefulWidget {
  const AdminPairLiveStatus({
    super.key,
    required this.knownIds,
    required this.loadDevices,
    this.onDevices,
    this.interval = adminDevicesRefreshInterval,
  });

  /// Phones that were already paired when the dialog opened.
  final Set<String> knownIds;
  final Future<List<Map<String, dynamic>>> Function() loadDevices;

  /// Every successful read, so the list behind the dialog updates too.
  final void Function(List<Map<String, dynamic>> devices)? onDevices;
  final Duration interval;

  @override
  State<AdminPairLiveStatus> createState() => _AdminPairLiveStatusState();
}

class _AdminPairLiveStatusState extends State<AdminPairLiveStatus> {
  Timer? _timer;
  bool _reading = false;
  Map<String, dynamic>? _phone;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  Future<void> _poll() async {
    if (_reading) return;
    _reading = true;
    try {
      final devices = await widget.loadDevices();
      if (!mounted) return;
      widget.onDevices?.call(devices);
      Map<String, dynamic>? fresh;
      for (final d in devices) {
        if (d['revoked'] == true) continue;
        if (!widget.knownIds.contains('${d['deviceId']}')) fresh = d;
      }
      if (fresh != null) setState(() => _phone = fresh);
    } catch (_) {
      // A failed read just leaves the line as it is; the next tick retries.
    } finally {
      _reading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = _phone;
    if (phone == null) {
      return Row(
        key: const Key('admin_pair_waiting'),
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Flexible(child: Text(tr('بانتظار اقتران الهاتف…'))),
        ],
      );
    }
    final name = '${phone['deviceName'] ?? phone['deviceId']}';
    final trusted = phone['keyStatus'] == 'verified';
    return Row(
      key: const Key('admin_pair_done'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          trusted ? Icons.check_circle : Icons.hourglass_top,
          size: IconScale.action,
          color: trusted ? AppColors.success : AppColors.warning,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            trusted
                ? tr('اقترن الهاتف «{name}» وتم توثيقه', {'name': name})
                : tr('اقترن الهاتف «{name}» وبانتظار التوثيق', {'name': name}),
          ),
        ),
      ],
    );
  }
}
