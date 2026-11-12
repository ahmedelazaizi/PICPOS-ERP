import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../core/theme/app_colors.dart';
import '../../data/providers/desk_transfer_provider.dart';
import '../../services/inventory/desk_transfer_gateway.dart';

typedef WarehouseChoice = ({int id, String name});

/// One side of the transfer form: the warehouse and, under it, the location
/// inside it - «موقع الإرسال» (source) / «موقع الاستلام» (destination). The
/// location list is that warehouse's tree (indented by depth); «بدون موقع» is
/// the default and means the warehouse's own default place.
class TransferEndpointPanel extends ConsumerWidget {
  const TransferEndpointPanel({
    super.key,
    required this.isSource,
    required this.warehouses,
    required this.warehouseId,
    required this.locationId,
    required this.onWarehouse,
    required this.onLocation,
  });

  final bool isSource;
  final AsyncValue<List<WarehouseChoice>> warehouses;
  final int? warehouseId;
  final int? locationId;
  final ValueChanged<int?> onWarehouse;
  final ValueChanged<int?> onLocation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locations = warehouseId == null ? null : ref.watch(transferLocationsProvider(warehouseId!));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        warehouses.when(
          data: (list) => DropdownButtonFormField<int>(
            key: ValueKey('${isSource ? 'src' : 'dst'}-wh-$warehouseId'),
            isExpanded: true,
            initialValue: list.any((w) => w.id == warehouseId) ? warehouseId : null,
            decoration: InputDecoration(
              labelText: isSource ? tr('تحويل من (المصدر)') : tr('تحويل إلى (الوجهة)'),
              border: const OutlineInputBorder(),
              prefixIcon: Icon(
                isSource ? PhosphorIconsBold.arrowUpRight : PhosphorIconsBold.arrowDownLeft,
                color: isSource ? AppColors.error : Colors.green,
              ),
            ),
            items: [
              for (final w in list)
                DropdownMenuItem(value: w.id, child: Text(w.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: onWarehouse,
            validator: (v) => v == null ? tr('مطلوب') : null,
          ),
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => Text(tr('خطأ')),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int?>(
          key: ValueKey('${isSource ? 'src' : 'dst'}-loc-$warehouseId-$locationId'),
          isExpanded: true,
          initialValue: locationId,
          decoration: InputDecoration(
            labelText: isSource ? tr('موقع الإرسال') : tr('موقع الاستلام'),
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(PhosphorIconsBold.mapPin),
          ),
          items: [
            DropdownMenuItem<int?>(value: null, child: Text(tr('بدون موقع'))),
            for (final o in locations?.asData?.value ?? const <TransferLocationOption>[])
              DropdownMenuItem<int?>(
                value: o.id,
                child: Text('${'   ' * (o.depth - 1)}${o.label}', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: warehouseId == null ? null : onLocation,
        ),
      ],
    );
  }
}
