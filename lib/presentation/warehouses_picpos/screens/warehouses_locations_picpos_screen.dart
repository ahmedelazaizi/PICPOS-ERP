import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/providers.dart' show Warehouse;
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../widgets/permission_guard.dart';
import '../providers/warehouse_locations_providers.dart';
import '../widgets/locations_tree_view.dart';
import '../widgets/warehouse_actions.dart';
import '../widgets/warehouse_ui_common.dart';
import 'warehouse_card_picpos_screen.dart';

/// «إدارة المستودعات والمواقع» — قائمةُ المستودعات (يميناً) وشجرةُ مواقع
/// المستودع المحدَّد (يساراً)، مع إضافة/تعديل/تعطيل عبر الواجهة الرفيعة.
class WarehousesLocationsPicposScreen extends ConsumerStatefulWidget {
  const WarehousesLocationsPicposScreen({super.key});

  @override
  ConsumerState<WarehousesLocationsPicposScreen> createState() =>
      _WarehousesLocationsPicposScreenState();
}

class _WarehousesLocationsPicposScreenState
    extends ConsumerState<WarehousesLocationsPicposScreen> {
  int? _selectedId;

  @override
  Widget build(BuildContext context) {
    final manage = canManageWarehouses(ref);
    final list = ref.watch(warehousesListProvider);
    final warehouses = list.value ?? const <Warehouse>[];
    final selected =
        warehouses.where((w) => w.id == _selectedId).firstOrNull ??
        warehouses.firstOrNull;
    return PicPosScreenScaffold(
      title: tr('إدارة المستودعات والمواقع'),
      subtitle: tr('المستودعات وشجرة مواقع التخزين'),
      icon: PhosphorIconsBold.mapPin,
      keepTitle: true,
      headerActions: [
        if (manage) ...[
          if (selected != null) ...[
            Tooltip(
              message: tr('إضافة موقع'),
              child: OutlinedButton.icon(
                onPressed: () => addLocation(context, ref, selected.id),
                icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
                label: Text(tr('إضافة موقع')),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Tooltip(
            message: tr('إضافة مستودع'),
            child: FilledButton.icon(
              onPressed: () async {
                final id = await addOrEditWarehouse(context, ref);
                if (id != null) setState(() => _selectedId = id);
              },
              icon: const Icon(
                PhosphorIconsBold.warehouse,
                size: IconScale.small,
              ),
              label: Text(tr('إضافة مستودع')),
            ),
          ),
        ],
      ],
      body: PermissionGuard(
        permission: PermissionCodes.warehousesView,
        fallback: const PermissionDeniedView(),
        child: list.when(
          loading: () => const PicPosSkeleton(),
          error: (e, _) => Center(child: Text('$e')),
          data: (all) => all.isEmpty || selected == null
              ? PicPosEmptyState(
                  icon: PhosphorIconsBold.warehouse,
                  title: tr('لا توجد مستودعات'),
                )
              : LayoutBuilder(
                  builder: (context, c) => Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: c.maxWidth >= 900 ? 280 : 232,
                        child: _list(all, selected),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: _detail(selected, manage)),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _list(List<Warehouse> all, Warehouse selected) => PicPosListBox(
    child: ListView(
      children: [
        for (final w in all)
          ListTile(
            key: ValueKey('warehouse-tile-${w.id}'),
            dense: true,
            selected: w.id == selected.id,
            selectedTileColor: context.picposSel,
            leading: Icon(
              w.isActive
                  ? PhosphorIconsBold.warehouse
                  : PhosphorIconsBold.prohibit,
              size: IconScale.action,
            ),
            title: Text(trData(w.name), overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                if ((w.code ?? '').isNotEmpty) w.code!,
                warehouseTypeLabel(w.type),
                if (!w.isActive) tr('معطل'),
              ].join(' · '),
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => setState(() => _selectedId = w.id),
          ),
      ],
    ),
  );

  Widget _detail(Warehouse w, bool manage) => PicPosBox(
    radius: 17,
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('مواقع: {name}', {'name': trData(w.name)}),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    body: WarehouseCardPicposScreen(warehouseId: w.id),
                  ),
                ),
              ),
              icon: const Icon(PhosphorIconsBold.identificationCard, size: IconScale.small),
              label: Text(tr('بطاقة المستودع')),
            ),
            if (manage) ...[
              OutlinedButton.icon(
                onPressed: () => addOrEditWarehouse(context, ref, existing: w),
                icon: const Icon(PhosphorIconsBold.pencilSimple, size: IconScale.small),
                label: Text(tr('تعديل')),
              ),
              OutlinedButton.icon(
                style: w.isActive
                    ? PicPosButtonStyles.dangerOutlined(context)
                    : null,
                onPressed: () => toggleWarehouseActive(context, ref, w),
                icon: Icon(
                  w.isActive
                      ? PhosphorIconsBold.prohibit
                      : PhosphorIconsBold.checkCircle,
                  size: IconScale.small,
                ),
                label: Text(w.isActive ? tr('تعطيل') : tr('تفعيل')),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        Expanded(child: LocationsTreeView(warehouseId: w.id)),
      ],
    ),
  );
}
