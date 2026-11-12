import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/i18n/tr.dart';
import '../../../domain/models/item_card_data.dart';
import '../../picpos_shell/picpos_empty_state.dart';
import '../../warehouses_picpos/providers/warehouse_locations_providers.dart'
    show activeLocationChoicesProvider;
import '../../widgets/permission_guard.dart' show PermissionMaskedText;
import '../../../core/permissions/permission_codes.dart';
import '../providers/item_card_actions.dart';
import 'item_card_common.dart';

/// مستودعات النظام الفعّالة، وعند تعذّر تحميلها مستودعات أرصدة الصنف.
List<({int id, String name})> _warehouseChoices(WidgetRef ref, ItemCardData d) {
  final all = ref.watch(itemCardWarehousesProvider).value;
  if (all != null && all.isNotEmpty) return all;
  return [for (final w in d.warehouses) (id: w.warehouseId, name: w.warehouseName)];
}

/// التسعير: الأسعار العامة + سعر البيع لكل مستودع (يُعدَّل بصلاحية السعر).
class ItemPricingTab extends ConsumerWidget {
  const ItemPricingTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = data.product;
    final perms = ref.watch(itemCardPermsProvider).value ?? const ItemCardPerms();
    final whs = _warehouseChoices(ref, data);
    final prices = {
      for (final w in data.warehouses) w.warehouseId: w.warehousePrice,
    };
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FactGrid([
            (tr('سعر البيع'), money(p.salePrice)),
            (tr('سعر الجملة'), money(p.wholesalePrice)),
            (tr('سعر طلبات'), money(p.priceTalabat)),
            (tr('سعر كريم'), money(p.priceCareem)),
            (tr('سعر أشيائي'), money(p.priceAshyae)),
          ]),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('${tr('التكلفة')}: '),
              PermissionMaskedText(
                permission: PermissionCodes.productsCostView,
                text: money(p.costPrice),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(tr('أسعار المستودعات'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          if (whs.isEmpty)
            PicPosEmptyState(
              icon: PhosphorIconsBold.tray,
              title: tr('لا أسعار خاصة بالمستودعات'),
            ),
          for (final w in whs)
            _PriceRow(
              key: ValueKey('wh-price-${w.id}'),
              productId: p.id,
              warehouseId: w.id,
              name: w.name,
              price: prices[w.id],
              editable: perms.price,
            ),
        ],
      ),
    );
  }
}

class _PriceRow extends ConsumerStatefulWidget {
  const _PriceRow({
    super.key,
    required this.productId,
    required this.warehouseId,
    required this.name,
    required this.price,
    required this.editable,
  });

  final int productId;
  final int warehouseId;
  final String name;
  final double? price;
  final bool editable;

  @override
  ConsumerState<_PriceRow> createState() => _PriceRowState();
}

class _PriceRowState extends ConsumerState<_PriceRow> {
  late final TextEditingController _c = TextEditingController(
    text: widget.price == null ? '' : money(widget.price!),
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = double.tryParse(_c.text.trim());
    final err = v == null
        ? 'price'
        : await ref
              .read(itemCardActionsProvider)
              .saveWarehousePrice(widget.productId, widget.warehouseId, v);
    if (mounted) showSaveResult(context, err);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(trData(widget.name))),
        if (widget.editable)
          ItemField(
            controller: _c,
            label: tr('سعر البيع'),
            number: true,
            width: 160,
          )
        else
          Text(widget.price == null ? '—' : money(widget.price!)),
        if (widget.editable)
          IconButton(
            tooltip: tr('حفظ'),
            icon: const Icon(PhosphorIconsBold.floppyDisk),
            onPressed: _save,
          ),
      ],
    ),
  );
}

/// الهوية والوحدات: الباركودات (إضافة/حذف) والوحدات ومعاملات التحويل وبيانات الميزان.
class ItemIdentityTab extends ConsumerStatefulWidget {
  const ItemIdentityTab({super.key, required this.data});

  final ItemCardData data;

  @override
  ConsumerState<ItemIdentityTab> createState() => _ItemIdentityTabState();
}

class _ItemIdentityTabState extends ConsumerState<ItemIdentityTab> {
  final _newBarcode = TextEditingController();

  @override
  void dispose() {
    _newBarcode.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final err = await ref
        .read(itemCardActionsProvider)
        .addBarcode(widget.data.product.id, _newBarcode.text);
    if (!mounted) return;
    if (err == null) _newBarcode.clear();
    showSaveResult(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final p = d.product;
    final perms = ref.watch(itemCardPermsProvider).value ?? const ItemCardPerms();
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr('الباركودات'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if ((p.barcode ?? '').isNotEmpty)
                Chip(label: Text('${p.barcode} (${tr('أساسي')})')),
              for (final b in d.barcodeRows)
                Chip(
                  key: ValueKey('barcode-${b.id}'),
                  label: Text(b.barcode),
                  onDeleted: perms.barcode
                      ? () => ref
                            .read(itemCardActionsProvider)
                            .removeBarcode(p.id, b.id)
                      : null,
                ),
              for (final b in d.barcodes)
                if (b != p.barcode && !d.barcodeRows.any((r) => r.barcode == b))
                  Chip(label: Text(b)),
            ],
          ),
          if (perms.barcode)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  ItemField(controller: _newBarcode, label: tr('باركود إضافي')),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    key: const Key('add_barcode'),
                    onPressed: _add,
                    child: Text(tr('إضافة')),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Text(tr('الوحدات'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          if (d.units.isEmpty)
            Text(tr('لا وحدات إضافية لهذا الصنف'))
          else
            for (final u in d.units)
              _UnitRow(
                key: ValueKey('unit-${u.id ?? u.name}'),
                productId: p.id,
                unit: u,
                editable: perms.units && u.id != null && !u.isBase,
              ),
          const SizedBox(height: 16),
          FactGrid([
            (tr('نوع الميزان'), p.scaleType ?? ''),
            (tr('رقم PLU'), p.scalePluNumber?.toString() ?? ''),
            (tr('يباع بالوزن'), yesNo(p.isSoldByWeight)),
            (tr('سعر الكيلو'), p.pricePerUnit == null ? '' : money(p.pricePerUnit!)),
            (tr('التوفر حسب الفرع'), tr('غير معروض')),
          ]),
        ],
      ),
    );
  }
}

class _UnitRow extends ConsumerStatefulWidget {
  const _UnitRow({
    super.key,
    required this.productId,
    required this.unit,
    required this.editable,
  });

  final int productId;
  final ItemUnitRow unit;
  final bool editable;

  @override
  ConsumerState<_UnitRow> createState() => _UnitRowState();
}

class _UnitRowState extends ConsumerState<_UnitRow> {
  late final _factor = TextEditingController(text: widget.unit.factor.toString());
  late final _price = TextEditingController(text: money(widget.unit.salePrice));

  @override
  void dispose() {
    _factor.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final f = double.tryParse(_factor.text.trim());
    final pr = double.tryParse(_price.text.trim());
    final err = (f == null || pr == null)
        ? 'unit'
        : await ref
              .read(itemCardActionsProvider)
              .saveUnit(widget.productId, widget.unit.id!, factor: f, salePrice: pr);
    if (mounted) showSaveResult(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.unit;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(u.isBase ? '${u.name} (${tr('أساسية')})' : u.name),
          ),
          Expanded(child: Text(u.barcode ?? '—')),
          ItemField(
            controller: _factor,
            label: tr('معامل التحويل'),
            enabled: widget.editable,
            number: true,
            width: 130,
          ),
          const SizedBox(width: 8),
          ItemField(
            controller: _price,
            label: tr('السعر'),
            enabled: widget.editable,
            number: true,
            width: 130,
          ),
          if (widget.editable)
            IconButton(
              tooltip: tr('حفظ'),
              icon: const Icon(PhosphorIconsBold.floppyDisk),
              onPressed: _save,
            ),
        ],
      ),
    );
  }
}

/// مواقع المخزون: تعيين/إلغاء مواقع الصنف لكل مستودع.
class ItemLocationsTab extends ConsumerWidget {
  const ItemLocationsTab({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perms = ref.watch(itemCardPermsProvider).value ?? const ItemCardPerms();
    final whs = _warehouseChoices(ref, data);
    final shown = [
      for (final w in whs)
        if (perms.locations ||
            data.locations.any((l) => l.warehouseId == w.id))
          w,
    ];
    if (shown.isEmpty) {
      return PicPosEmptyState(
        icon: PhosphorIconsBold.mapPin,
        title: tr('لا مواقع معيّنة لهذا الصنف'),
      );
    }
    return ListView(
      children: [
        for (final w in shown)
          _WarehouseLocations(
            key: ValueKey('loc-wh-${w.id}'),
            productId: data.product.id,
            warehouseId: w.id,
            name: w.name,
            rows: [
              for (final l in data.locations)
                if (l.warehouseId == w.id && l.locationId != null) l,
            ],
            editable: perms.locations,
          ),
      ],
    );
  }
}

class _WarehouseLocations extends ConsumerStatefulWidget {
  const _WarehouseLocations({
    super.key,
    required this.productId,
    required this.warehouseId,
    required this.name,
    required this.rows,
    required this.editable,
  });

  final int productId;
  final int warehouseId;
  final String name;
  final List<ItemLocationRow> rows;
  final bool editable;

  @override
  ConsumerState<_WarehouseLocations> createState() => _WarehouseLocationsState();
}

class _WarehouseLocationsState extends ConsumerState<_WarehouseLocations> {
  int? _pick;
  bool _primary = false;

  List<({int locationId, bool isPrimary})> get _current => [
    for (final l in widget.rows)
      (locationId: l.locationId!, isPrimary: l.isPrimary),
  ];

  Future<void> _apply(List<({int locationId, bool isPrimary})> next) async {
    try {
      await ref
          .read(itemCardActionsProvider)
          .replaceLocations(widget.productId, widget.warehouseId, next);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final choices =
        ref.watch(activeLocationChoicesProvider(widget.warehouseId)).value ??
        const [];
    final assigned = {for (final l in widget.rows) l.locationId};
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(trData(widget.name), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (widget.rows.isEmpty) Text(tr('لا مواقع معيّنة لهذا الصنف')),
              for (final l in widget.rows)
                Chip(
                  key: ValueKey('assigned-${l.locationId}'),
                  label: Text(
                    '${l.code}'
                    '${(l.locationName ?? '').isEmpty ? '' : ' · ${l.locationName}'}'
                    '${l.isPrimary ? ' · ${tr('رئيسي')}' : ''}'
                    '${l.active ? '' : ' · ${tr('معطل')}'}',
                  ),
                  onDeleted: widget.editable
                      ? () => _apply([
                          for (final x in _current)
                            if (x.locationId != l.locationId) x,
                        ])
                      : null,
                ),
            ],
          ),
          if (widget.editable)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('loc-pick-${widget.warehouseId}'),
                      initialValue: _pick,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: tr('الموقع'),
                        isDense: true,
                      ),
                      items: [
                        for (final c in choices)
                          if (!assigned.contains(c.id))
                            DropdownMenuItem(value: c.id, child: Text(c.label)),
                      ],
                      onChanged: (v) => setState(() => _pick = v),
                    ),
                  ),
                  FilterChip(
                    label: Text(tr('موقع رئيسي')),
                    selected: _primary,
                    onSelected: (v) => setState(() => _primary = v),
                  ),
                  FilledButton(
                    key: ValueKey('loc-assign-${widget.warehouseId}'),
                    onPressed: _pick == null
                        ? null
                        : () async {
                            final id = _pick!;
                            setState(() => _pick = null);
                            await _apply([
                              ..._current,
                              (locationId: id, isPrimary: _primary),
                            ]);
                          },
                    child: Text(tr('تعيين')),
                  ),
                ],
              ),
            ),
          const Divider(height: 24),
        ],
      ),
    );
  }
}
