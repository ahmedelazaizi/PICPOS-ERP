import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart';
import '../../../domain/models/item_card_data.dart';
import '../../picpos_shell/picpos_surface.dart';
import '../providers/item_card_actions.dart';
import 'item_card_common.dart';

/// بطاقة «مستوى المخزون»: الإجمالي وشريط التقدّم مقابل الحدّ الأدنى والشارة.
class ItemStockLevelCard extends StatelessWidget {
  const ItemStockLevelCard({super.key, required this.data});

  final ItemCardData data;

  @override
  Widget build(BuildContext context) {
    final p = data.product;
    final total = data.stockTotal;
    final denom = (p.minStock * 3) > total ? p.minStock * 3 : total;
    final progress = denom <= 0 ? 0.0 : (total / denom).clamp(0.0, 1.0);
    final st = stockStatus(context, total, p.minStock);
    return Container(
      key: const Key('item_stock_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: context.picposHairline),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('مستوى المخزون'), style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Text(
            '${money(total)} ${data.unitName ?? ''}'.trim(),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            key: const Key('item_stock_progress'),
            value: progress,
            color: st.color,
            minHeight: 8,
          ),
          const SizedBox(height: 10),
          _kv(tr('الحد الأدنى'), money(p.minStock)),
          _kv(
            tr('حد إعادة الطلب'),
            data.reorderPoint == null ? '—' : money(data.reorderPoint!),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Chip(
              key: const Key('item_stock_status'),
              label: Text(st.label, style: TextStyle(color: st.color)),
              side: BorderSide(color: st.color),
              backgroundColor: st.color.withValues(alpha: 0.1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [Text(k), Text(v, style: const TextStyle(fontWeight: FontWeight.w700))],
    ),
  );
}

/// نظرة عامة: نموذج قابل للتعديل (بحسب الصلاحية) وبطاقة مستوى المخزون.
class ItemOverviewTab extends ConsumerStatefulWidget {
  const ItemOverviewTab({super.key, required this.data});

  final ItemCardData data;

  @override
  ConsumerState<ItemOverviewTab> createState() => _ItemOverviewTabState();
}

class _ItemOverviewTabState extends ConsumerState<ItemOverviewTab> {
  late final TextEditingController _name;
  late final TextEditingController _nameEn;
  late final TextEditingController _barcode;
  late final TextEditingController _brand;
  late final TextEditingController _minStock;
  late final TextEditingController _reorder;
  int? _categoryId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = widget.data;
    _name = TextEditingController(text: d.product.name);
    _nameEn = TextEditingController(text: d.nameEn ?? '');
    _barcode = TextEditingController(text: d.product.barcode ?? '');
    _brand = TextEditingController(text: d.brand ?? '');
    _minStock = TextEditingController(text: money(d.product.minStock));
    _reorder = TextEditingController(
      text: d.reorderPoint == null ? '' : money(d.reorderPoint!),
    );
    _categoryId = d.product.categoryId;
  }

  @override
  void dispose() {
    for (final c in [_name, _nameEn, _barcode, _brand, _minStock, _reorder]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(bool editCore, bool editExtras) async {
    final d = widget.data;
    final actions = ref.read(itemCardActionsProvider);
    setState(() => _saving = true);
    String? err;
    if (editCore) {
      err = await actions.saveCore(
        d.product,
        name: _name.text,
        categoryId: _categoryId,
        barcode: _barcode.text,
        minStock: double.tryParse(_minStock.text.trim()),
      );
    }
    if (err == null && editExtras) {
      err = await actions.saveExtras(
        d.product.id,
        nameEn: _nameEn.text,
        brand: _brand.text,
        reorderPoint: double.tryParse(_reorder.text.trim()),
      );
    }
    if (!mounted) return;
    setState(() => _saving = false);
    showSaveResult(context, err);
  }

  @override
  Widget build(BuildContext context) {
    final perms = ref.watch(itemCardPermsProvider).value ?? const ItemCardPerms();
    final client = ref.watch(isClientModeProvider);
    final cats = ref.watch(itemCardCategoriesProvider).value ?? const [];
    final p = widget.data.product;
    final editCore = perms.edit;
    // name_en/brand/reorder_point: بلا مسار خادم ⇒ محلي ومستقل فقط.
    final editExtras = perms.edit && !client;
    return LayoutBuilder(
      builder: (context, c) {
        final form = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 16,
              runSpacing: 14,
              children: [
                ItemField(controller: _name, label: tr('الاسم'), enabled: editCore),
                ItemField(
                  controller: _nameEn,
                  label: tr('الاسم بالإنجليزية'),
                  enabled: editExtras,
                ),
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<int>(
                    key: const Key('item_category_field'),
                    initialValue: cats.any((x) => x.id == _categoryId)
                        ? _categoryId
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('التصنيف'),
                      isDense: true,
                    ),
                    items: [
                      for (final x in cats)
                        DropdownMenuItem(value: x.id, child: Text(trData(x.name))),
                    ],
                    onChanged: editCore ? (v) => setState(() => _categoryId = v) : null,
                  ),
                ),
                ItemField(controller: _barcode, label: tr('الباركود'), enabled: editCore),
                ItemField(controller: _brand, label: tr('العلامة التجارية'), enabled: editExtras),
                ItemField(
                  controller: _minStock,
                  label: tr('الحد الأدنى'),
                  enabled: editCore,
                  number: true,
                ),
                ItemField(
                  controller: _reorder,
                  label: tr('حد إعادة الطلب'),
                  enabled: editExtras,
                  number: true,
                ),
              ],
            ),
            const SizedBox(height: 14),
            FactGrid([
              (tr('الكود'), p.code),
              (tr('وحدة الأساس'), widget.data.unitName ?? ''),
              (tr('طريقة التكلفة'), tr('المتوسط المرجح (إعداد عام)')),
              (tr('نوع الصنف'), p.productType),
            ]),
            if (editCore || editExtras) ...[
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('item_overview_save'),
                onPressed: _saving ? null : () => _save(editCore, editExtras),
                child: Text(tr('حفظ')),
              ),
            ],
            if (client && editCore)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tr('الاسم الإنجليزي والعلامة وحد إعادة الطلب تُعدَّل على الخادم'),
                  style: TextStyle(color: context.picposMuted, fontSize: 12),
                ),
              ),
          ],
        );
        final card = ItemStockLevelCard(data: widget.data);
        if (c.maxWidth < 760) {
          return SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [card, const SizedBox(height: 16), form],
            ),
          );
        }
        return SingleChildScrollView(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: form),
              const SizedBox(width: 24),
              SizedBox(width: 300, child: card),
            ],
          ),
        );
      },
    );
  }
}
