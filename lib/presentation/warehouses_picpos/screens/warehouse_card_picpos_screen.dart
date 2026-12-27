import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/stock_read_scope_provider.dart';
import '../../../data/providers/providers.dart' show Warehouse;
import '../../picpos_shell/b/picpos_b.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../picpos_shell/picpos_screen_scaffold.dart';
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
    final showStock = ref.watch(canViewStockBalancesProvider);
    String dash(String? v) => (v == null || v.isEmpty) ? '—' : v;
    final info = PicPosBox(
      radius: 17,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                if (showPicker) ...[
                  DropdownButtonFormField<int>(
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
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        trData(w.name),
                        style: Theme.of(context).textTheme.titleLarge,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    PicPosPill(
                      w.isActive ? tr('نشط') : tr('معطل'),
                      tone: w.isActive ? PicPosTone.ok : PicPosTone.neutral,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (summary != null)
                  PicPosLedgerLines(
                    lines: [
                      // SEC-4: عددُ الأصناف وقيمةُ المخزون أرصدةٌ ⇒
                      // `inventory_view`.
                      if (showStock) ...[
                        PicPosLedgerLine(
                          tr('عدد الأصناف'),
                          '${summary.itemCount}',
                        ),
                        PicPosLedgerLine(
                          tr('قيمة المخزون'),
                          summary.stockValue.toStringAsFixed(3),
                        ),
                      ],
                      PicPosLedgerLine(
                        tr('عدد المواقع'),
                        '${summary.locationCount}',
                      ),
                      PicPosLedgerLine(
                        tr('مواقع فارغة'),
                        '${summary.emptyLocationCount}',
                      ),
                    ],
                  ),
                const Divider(height: 20),
                PicPosLedgerLines(
                  lines: [
                    PicPosLedgerLine(tr('الاسم'), trData(w.name)),
                    PicPosLedgerLine(tr('رمز المستودع'), dash(w.code)),
                    PicPosLedgerLine(tr('النوع'), warehouseTypeLabel(w.type)),
                    PicPosLedgerLine(tr('العنوان'), dash(w.address)),
                    PicPosLedgerLine(tr('ملاحظات'), dash(w.notes)),
                  ],
                ),
              ],
            ),
          ),
          if (manage)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          addOrEditWarehouse(context, ref, existing: w),
                      icon: const Icon(
                        PhosphorIconsBold.pencilSimple,
                        size: IconScale.small,
                      ),
                      label: Text(tr('تعديل')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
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
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final locations = PicPosBox(
      radius: 17,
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
    );
    return LayoutBuilder(
      builder: (context, c) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: c.maxWidth >= 900 ? 340 : 280, child: info),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: locations),
                const SizedBox(height: 12),
                Expanded(
                  flex: 2,
                  child: PicPosBox(
                    radius: 17,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: SingleChildScrollView(
                      child: TransferDocsPanel(warehouseId: warehouseId),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
