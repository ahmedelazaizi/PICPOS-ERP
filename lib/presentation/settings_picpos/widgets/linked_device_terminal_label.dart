import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../services/api/lan_paired_devices_provider.dart';
import '../../../services/api/lan_pairing_service.dart';

final _bindingProvider = FutureProvider.autoDispose
    .family<({int id, String name})?, String>(
      (ref, deviceId) => ref
          .watch(lanPairedDevicesServiceProvider)
          .terminalBindingOf(deviceId),
    );

class LinkedDeviceTerminalLabel extends ConsumerWidget {
  const LinkedDeviceTerminalLabel({
    super.key,
    required this.deviceId,
    this.branchId,
  });
  final String deviceId;
  final int? branchId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final binding = ref.watch(_bindingProvider(deviceId));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(tr('الفرع: {b}', {'b': branchId ?? '—'})),
        if (binding.hasError) Text(tr('تعذّر تحميل البيانات')),
        if (binding.asData?.value case final terminal?)
          Text('${tr('نقطة البيع')}: ${terminal.name}'),
      ],
    );
  }
}
