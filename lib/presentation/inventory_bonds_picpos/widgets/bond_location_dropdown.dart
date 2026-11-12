import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../warehouses_picpos/providers/warehouse_locations_providers.dart';

/// قائمةُ موقع رأس السند: «بدون موقع» أوّلاً ثم مواقعُ المستودع الفعّالة.
class BondLocationDropdown extends ConsumerWidget {
  const BondLocationDropdown({
    super.key,
    required this.warehouseId,
    required this.value,
    required this.onChanged,
  });

  final int warehouseId;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices =
        ref.watch(activeLocationChoicesProvider(warehouseId)).value ?? const [];
    return DropdownButtonFormField<int?>(
      key: ValueKey('bond-location-$warehouseId'),
      initialValue: choices.any((c) => c.id == value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: tr('الموقع'),
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      items: [
        DropdownMenuItem<int?>(value: null, child: Text(tr('بدون موقع'))),
        for (final c in choices)
          DropdownMenuItem<int?>(
            value: c.id,
            child: Text(c.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
