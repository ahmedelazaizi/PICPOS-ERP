import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/stock_read_scope_provider.dart';
import '../../../data/providers/providers.dart' show Warehouse;
import '../../picpos_shell/picpos_content_card.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_kpi_row.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../../stock_transfer_picpos/transfer_docs_panel.dart';
import '../../widgets/permission_guard.dart';
import '../providers/warehouse_locations_providers.dart';
import '../widgets/locations_tree_view.dart';
import '../widgets/warehouse_actions.dart';
import '../widgets/warehouse_ui_common.dart';

/// «بطاقة المستودع» — الاسم · الرمز · العنوان · الحالة · الملاحظات، وملخّصُ
/// المواقع التابعة له، وتعديلُه. تُفتح من «إدارة المستودعات والمواقع» بمعرِّف
/// المستودع، أو من القائمة فتعرض منتقياً للمستودع.
class WarehouseCardPicposScreen extends ConsumerStatefulWidget {
  const WarehouseCardPicposScreen({super.key, this.warehouseId});

  final int? warehouseId;

  @override
  ConsumerState<WarehouseCardPicposScreen> createState() =>
      _WarehouseCardPicposScreenState();
}

class _WarehouseCardPicposScreenState
    extends ConsumerState<WarehouseCardPicposScreen> {
  int? _id;

  @override
  void initState() {
    super.initState();
    _id = widget.warehouseId;
  }

  @override
  Widget build(BuildContext context) {
    final manage = canManageWarehouses(ref);
    final all = ref.watch(warehousesListProvider).value ?? const <Warehouse>[];
    final id = _id ?? all.firstOrNull?.id;
    return PicPosScreenScaffold(
      title: tr('بطاقة المستودع'),
      subtitle: tr('بيانات المستودع ومواقعه'),
      icon: PhosphorIconsBold.identificationCard,
      onBack: widget.warehouseId != null
          ? () => Navigator.of(context).maybePop()
          : null,
      body: PermissionGuard(
        permission: PermissionCodes.warehousesView,
        fallback: const PermissionDeniedView(),
        child: id == null
            ? PicPosEmptyState(
                icon: PhosphorIconsBold.warehouse,
                title: tr('لا توجد مستودعات'),
              )
            : _Card(
                warehouseId: id,
                all: all,
                manage: manage,
                showPicker: widget.warehouseId == null,
                onPick: (v) => setState(() => _id = v),
              ),
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card({
    required this.warehouseId,
    required this.all,
    required this.manage,
    required this.showPicker,
    required this.onPick,
  });

  final int warehouseId;
  final List<Warehouse> all;
  final bool manage;
  final bool showPicker;
  final ValueChanged<int?> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wAsync = ref.watch(warehouseByIdProvider(warehouseId));
    final summary = ref.watch(warehouseSummaryProvider(warehouseId)).value;
    final w = wAsync.value;
    if (w == null) {
      return wAsync.isLoading
          ? const Center(child: CircularProgressIndicator())
          : PicPosEmptyState(
              icon: PhosphorIconsBold.warehouse,
              title: tr('المستودع غير موجود'),
            );
    }
    final muted = context.picposMuted;
    Widget field(String label, String? value) => SizedBox(
      width: 260,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: muted, fontSize: FontScale.caption)),
          const SizedBox(height: 2),
          Text(
            (value == null || value.isEmpty) ? '—' : value,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showPicker)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                width: 320,
                child: DropdownButtonFormField<int>(
                  initialValue: all.any((x) => x.id == warehouseId)
                      ? warehouseId
                      : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: tr('المستودع')),
                  items: [
                    for (final x in all)
                      DropdownMenuItem(
                        value: x.id,
                        child: Text(
                          trData(x.name),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: onPick,
                ),
              ),
            ),
          ),
        PicPosContentCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      trData(w.name),
                      style: Theme.of(context).textTheme.titleLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Chip(label: Text(w.isActive ? tr('نشط') : tr('معطل'))),
                  if (manage) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () =>
                          addOrEditWarehouse(context, ref, existing: w),
                      icon: const Icon(
                        PhosphorIconsBold.pencilSimple,
                        size: IconScale.small,
                      ),
                      label: Text(tr('تعديل')),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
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
              const SizedBox(height: 12),
              Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  field(tr('الاسم'), trData(w.name)),
                  field(tr('رمز المستودع'), w.code),
                  field(tr('النوع'), warehouseTypeLabel(w.type)),
                  field(tr('العنوان'), w.address),
                  field(tr('ملاحظات'), w.notes),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (summary != null)
          PicPosKpiRow(
            kpis: [
              // SEC-4: عددُ الأصناف وقيمةُ المخزون أرصدةٌ ⇒ `inventory_view`.
              if (ref.watch(canViewStockBalancesProvider)) ...[
                PicPosKpi(
                  label: tr('عدد الأصناف'),
                  value: '${summary.itemCount}',
                  icon: PhosphorIconsBold.package,
                  tint: Theme.of(context).colorScheme.primary,
                ),
                PicPosKpi(
                  label: tr('قيمة المخزون'),
                  value: summary.stockValue.toStringAsFixed(2),
                  icon: PhosphorIconsBold.coins,
                  tint: Theme.of(context).colorScheme.primary,
                ),
              ],
              PicPosKpi(
                label: tr('عدد المواقع'),
                value: '${summary.locationCount}',
                icon: PhosphorIconsBold.mapPin,
                tint: Theme.of(context).colorScheme.primary,
              ),
              PicPosKpi(
                label: tr('مواقع فارغة'),
                value: '${summary.emptyLocationCount}',
                icon: PhosphorIconsBold.tray,
                tint: Theme.of(context).colorScheme.primary,
              ),
            ],
          ),
        const SizedBox(height: 12),
        PicPosContentCard(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            height: 200,
            child: SingleChildScrollView(
              child: TransferDocsPanel(warehouseId: warehouseId),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: PicPosContentCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('المواقع التابعة'),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    if (manage)
                      OutlinedButton.icon(
                        onPressed: () => addLocation(context, ref, warehouseId),
                        icon: const Icon(PhosphorIconsBold.plus, size: IconScale.small),
                        label: Text(tr('إضافة موقع')),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(child: LocationsTreeView(warehouseId: warehouseId)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
