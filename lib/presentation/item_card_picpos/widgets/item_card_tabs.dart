import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../core/permissions/stock_read_access.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/stock_read_scope_provider.dart';
import '../../../domain/models/item_card_data.dart';
import '../../stock_transfer_picpos/transfer_docs_panel.dart';
import '../providers/item_card_actions.dart';
import 'item_card_common.dart';

export 'item_edit_tabs.dart';
export 'item_overview_tab.dart';

/// المستودعات: الرصيدُ والمحجوزُ ومتوسطُ التكلفة وسعرُ المستودع ومواقع الصنف فيه.
class ItemWarehousesTab extends StatelessWidget {
  const ItemWarehousesTab({super.key, required this.data});

  final ItemCardData data;

  String _locs(int warehouseId) {
    final codes = [
      for (final l in data.locations)
        if (l.warehouseId == warehouseId) l.code,
    ];
    return codes.isEmpty ? '—' : codes.join('، ');
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: _table()),
      TransferDocsExpander(productId: data.product.id),
    ],
  );

  Widget _table() => SimpleTable(
    headers: [
      tr('المستودع'),
      tr('الكمية'),
      tr('المحجوز'),
      tr('متوسط التكلفة'),
      tr('سعر المستودع'),
      tr('المواقع'),
    ],
    rows: [
      for (final w in data.warehouses)
        [
          trData(w.warehouseName),
          money(w.quantity),
          money(w.reserved),
          money(w.averageCost),
          w.warehousePrice == null ? '—' : money(w.warehousePrice!),
          _locs(w.warehouseId),
        ],
    ],
    empty: tr('لا أرصدة لهذا الصنف في أي مستودع'),
  );
}

/// الحركة: حركاتُ المخزون للصنف (الأحدثُ أوّلاً) بمرشّحَي المستودع والنوع.
class ItemMovementsTab extends ConsumerStatefulWidget {
  const ItemMovementsTab({super.key, required this.productId});

  final int productId;

  @override
  ConsumerState<ItemMovementsTab> createState() => _ItemMovementsTabState();
}

class _ItemMovementsTabState extends ConsumerState<ItemMovementsTab> {
  int? _warehouse;
  String? _type;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(productMovementsProvider(widget.productId));
    // SEC-4: حركاتُ مستودعاتٍ خارج نطاق المستخدم لا تُعرض.
    final readableAsync = ref.watch(readableStockWarehouseIdsProvider);
    if (!readableAsync.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    final readable = readableAsync.value;
    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('$e')),
      data: (all) {
        final moves = [
          for (final m in all)
            if (StockReadAccess.inScope(readable, m.warehouseId)) m,
        ];
        final whs = <int, String>{
          for (final m in moves) m.warehouseId: m.warehouseName ?? '#${m.warehouseId}',
        };
        final types = {for (final m in moves) m.movementType};
        final sorted = [
          for (final m in moves)
            if ((_warehouse == null || m.warehouseId == _warehouse) &&
                (_type == null || m.movementType == _type))
              m,
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return Column(
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<int?>(
                    key: const Key('movement_warehouse_filter'),
                    initialValue: _warehouse,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('المستودع'), isDense: true),
                    items: [
                      DropdownMenuItem(value: null, child: Text(tr('الكل'))),
                      for (final e in whs.entries)
                        DropdownMenuItem(value: e.key, child: Text(trData(e.value))),
                    ],
                    onChanged: (v) => setState(() => _warehouse = v),
                  ),
                ),
                SizedBox(
                  width: 220,
                  child: DropdownButtonFormField<String?>(
                    key: const Key('movement_type_filter'),
                    initialValue: _type,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: tr('النوع'), isDense: true),
                    items: [
                      DropdownMenuItem(value: null, child: Text(tr('الكل'))),
                      for (final t in types) DropdownMenuItem(value: t, child: Text(t)),
                    ],
                    onChanged: (v) => setState(() => _type = v),
                  ),
                ),
              ],
            ),
            Expanded(
              child: SimpleTable(
                headers: [
                  tr('التاريخ'),
                  tr('المستودع'),
                  tr('النوع'),
                  tr('الكمية'),
                  tr('الرصيد بعد'),
                ],
                rows: [
                  for (final m in sorted.take(300))
                    [
                      m.createdAt.toIso8601String().substring(0, 10),
                      trData(m.warehouseName ?? ''),
                      m.movementType,
                      money(m.quantity),
                      money(m.balanceAfter),
                    ],
                ],
                empty: tr('لا توجد حركات لهذا الصنف'),
              ),
            ),
            TransferDocsExpander(productId: widget.productId),
          ],
        );
      },
    );
  }
}

/// الإعدادات: خياراتُ الصنف؛ الأعلام الأربعة تُعدَّل بصلاحية التعديل.
class ItemSettingsTab extends ConsumerWidget {
  const ItemSettingsTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = data.product;
    final perms = ref.watch(itemCardPermsProvider).value ?? const ItemCardPerms();
    final actions = ref.read(itemCardActionsProvider);
    Widget flag(String key, String label, bool value, bool enabled,
        Future<String?> Function(bool) save) {
      return SwitchListTile(
        key: Key(key),
        dense: true,
        title: Text(label),
        value: value,
        onChanged: enabled
            ? (v) async {
                final err = await save(v);
                if (context.mounted) showSaveResult(context, err);
              }
            : null,
      );
    }

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          flag('flag_active', tr('نشط'), p.isActive, perms.edit,
              (v) => actions.saveCore(p, isActive: v)),
          flag('flag_track', tr('تتبع المخزون'), p.trackInventory, perms.edit,
              (v) => actions.saveCore(p, trackInventory: v)),
          flag('flag_negative', tr('السماح بالبيع بالسالب'), p.allowNegativeSale,
              perms.edit, (v) => actions.saveCore(p, allowNegativeSale: v)),
          flag('flag_expiry', tr('تتبع الصلاحية'), p.trackExpiry,
              perms.edit && perms.expiry, (v) => actions.saveCore(p, trackExpiry: v)),
          const SizedBox(height: 12),
          FactGrid([
            (tr('مقفل'), yesNo(p.isLocked)),
            (tr('أيام الصلاحية الافتراضية'), '${p.defaultShelfDays}'),
            (tr('التنبيه قبل (يوم)'), '${p.alertDaysBefore}'),
            (tr('نسبة الضريبة'), money(p.taxRate)),
            (tr('معفى من الضريبة'), yesNo(p.taxExempt)),
            (tr('الحد الأدنى'), money(p.minStock)),
          ]),
        ],
      ),
    );
  }
}

/// الملفات والمحاسبة: الصورة والوصف والضريبة وأكواد الفاتورة الإلكترونية.
/// الحسابات (مخزون/تكلفة/إيراد) لا تُخزَّن على الصنف: تُرحَّل من الحسابات
/// الافتراضية للنظام، ولا مسار حفظ لها في حوار الصنف، فتُعرض للقراءة فقط.
class ItemFilesTab extends StatelessWidget {
  const ItemFilesTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    return SingleChildScrollView(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 160,
            height: 160,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: Theme.of(context).dividerColor),
              borderRadius: BorderRadius.circular(8),
            ),
            child: p.imageData == null
                ? Text(tr('لا توجد صورة'))
                : Image.memory(p.imageData!, fit: BoxFit.cover),
          ),
          const SizedBox(width: 24),
          Expanded(
            child: FactGrid([
              (tr('الوصف'), p.description ?? ''),
              (tr('نسبة الضريبة'), money(p.taxRate)),
              (tr('معفى من الضريبة'), yesNo(p.taxExempt)),
              (tr('كود EGS'), data.egsCode ?? ''),
              (tr('كود GPC'), data.gpcCode ?? ''),
              (tr('نوع ضريبة الصنف'), data.itemTaxType ?? ''),
              (tr('النوع الفرعي للضريبة'), data.itemTaxSubtype ?? ''),
              (tr('حسابات الصنف'), tr('من الحسابات الافتراضية للنظام')),
            ]),
          ),
        ],
      ),
    );
  }
}
