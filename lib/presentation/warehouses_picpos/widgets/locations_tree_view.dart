import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart' show WarehouseLocationNode;
import '../../../data/providers/stock_read_scope_provider.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../providers/warehouse_locations_providers.dart';
import 'location_edit_dialog_picpos.dart';
import 'warehouse_ui_common.dart';

/// شجرةُ مواقع مستودعٍ واحد: الرمز · الاسم · النوع · الرصيد · الحالة · إجراءات.
/// الإجراءاتُ (تعديل/تعطيل/تفعيل) لمن يملك `warehouses_manage` وعلى جهازٍ
/// يكتب محلّياً فقط.
class LocationsTreeView extends ConsumerWidget {
  const LocationsTreeView({super.key, required this.warehouseId});

  final int warehouseId;

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    List<WarehouseLocationNode> tree,
    WarehouseLocationNode node,
  ) async {
    final draft = await showLocationEditDialog(
      context,
      warehouseId: warehouseId,
      tree: tree,
      existing: node,
    );
    if (draft == null || !context.mounted) return;
    await _run(
      context,
      ref,
      () => ref.read(warehouseLocationsRepositoryProvider).saveLocation(draft),
    );
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<Object?> Function() action,
  ) async {
    try {
      await action();
      refreshWarehouseData(ref, warehouseId);
    } catch (e) {
      if (context.mounted) showWarehouseError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tree = ref.watch(warehouseLocationTreeProvider(warehouseId));
    final qty =
        ref.watch(warehouseLocationQuantitiesProvider(warehouseId)).value ??
        const <int, double>{};
    final manage = canManageWarehouses(ref);
    // SEC-4: رصيدُ الموقع من الأرصدة ⇒ `inventory_view`، وإلا «—».
    final showQty = ref.watch(canViewStockBalancesProvider);
    return tree.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (roots) {
        final rows = flattenLocationTree(roots);
        if (rows.isEmpty) {
          return PicPosEmptyState(
            icon: PhosphorIconsBold.mapPin,
            title: tr('لا توجد مواقع في هذا المستودع'),
          );
        }
        return Column(
          children: [
            _HeaderRow(manage: manage),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                // آخرُ صفٍّ يصعد فوق زرّ المساعد العائم.
                padding: const EdgeInsets.only(bottom: 56),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, i) {
                  final n = rows[i];
                  final active = n.row['is_active'] == 1;
                  return KeyedSubtree(
                    key: ValueKey('location-row-${n.id}'),
                    child: _LocationRow(
                      node: n,
                      quantity: showQty ? (qty[n.id] ?? 0) : null,
                      active: active,
                      manage: manage,
                      onEdit: () => _edit(context, ref, roots, n),
                      onToggle: () => _run(
                        context,
                        ref,
                        () => ref
                            .read(warehouseLocationsRepositoryProvider)
                            .setLocationActive(n.id, !active),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.manage});

  final bool manage;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge?.copyWith(
      color: context.picposMuted,
      fontWeight: FontWeight.w700,
    );
    Widget cell(String t, int flex) => Expanded(
      flex: flex,
      child: Text(t, style: style),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          cell(tr('رمز الموقع'), 4),
          cell(tr('الاسم'), 3),
          cell(tr('النوع'), 2),
          cell(tr('الرصيد'), 2),
          cell(tr('الحالة'), 2),
          if (manage) const SizedBox(width: 96),
        ],
      ),
    );
  }
}

class _LocationRow extends StatelessWidget {
  const _LocationRow({
    required this.node,
    required this.quantity,
    required this.active,
    required this.manage,
    required this.onEdit,
    required this.onToggle,
  });

  final WarehouseLocationNode node;
  final double? quantity;
  final bool active;
  final bool manage;
  final VoidCallback onEdit;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final muted = active ? null : context.picposMuted;
    final text = Theme.of(context).textTheme.bodyMedium?.copyWith(color: muted);
    final name = node.row['name'] as String?;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                start: 16.0 * (node.depth - 1),
              ),
              child: Text(
                node.isDefault ? tr('بدون موقع') : node.code,
                style: text?.copyWith(fontWeight: FontWeight.w600),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              name ?? '—',
              style: text,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              node.isDefault
                  ? '—'
                  : locationTypeLabel(node.row['location_type'] as String?),
              style: text,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(quantity?.toStringAsFixed(2) ?? '—', style: text),
          ),
          Expanded(
            flex: 2,
            child: Text(active ? tr('نشط') : tr('معطل'), style: text),
          ),
          if (manage)
            SizedBox(
              width: 96,
              child: node.isDefault
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: tr('تعديل'),
                          icon: const Icon(
                            PhosphorIconsBold.pencilSimple,
                            size: IconScale.action,
                          ),
                          onPressed: onEdit,
                        ),
                        IconButton(
                          tooltip: active ? tr('تعطيل') : tr('تفعيل'),
                          icon: Icon(
                            active
                                ? PhosphorIconsBold.prohibit
                                : PhosphorIconsBold.checkCircle,
                            size: IconScale.action,
                          ),
                          onPressed: onToggle,
                        ),
                      ],
                    ),
            ),
        ],
      ),
    );
  }
}
