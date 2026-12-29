// ربطُ إضافةٍ بصنفٍ مخزونيّ: مع كلِّ إضافةٍ مباعة يُخصَم من الصنف المرتبط
// الكميةُ المحدّدة بوحدته الأساسية، وتُقيَّد تكلفتُها.
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../core/design_system/type_scale.dart';
import '../../../core/i18n/tr.dart';
import '../../../data/providers/providers.dart' show ModifierItemData, Product;

/// اختيارُ المستخدم: `productId` فارغٌ يعني فكَّ الربط.
typedef ModifierStockLink = ({int? productId, double quantity});

/// `null` إن أُغلق الحوارُ بلا حفظ. [products] كلُّ الأصناف؛ يُعرَض منها ما له
/// مخزون.
Future<ModifierStockLink?> showModifierStockLinkDialog(
  BuildContext context, {
  required ModifierItemData item,
  required List<Product> products,
}) =>
    showDialog<ModifierStockLink>(
      context: context,
      builder: (_) => _StockLinkDialog(
        item: item,
        products: [
          for (final p in products)
            if (p.trackInventory) p,
        ],
      ),
    );

class _StockLinkDialog extends StatefulWidget {
  const _StockLinkDialog({required this.item, required this.products});

  final ModifierItemData item;
  final List<Product> products;

  @override
  State<_StockLinkDialog> createState() => _StockLinkDialogState();
}

class _StockLinkDialogState extends State<_StockLinkDialog> {
  late int? _productId = widget.item.linkedProductId;
  late final _quantity = TextEditingController(
      text: widget.item.stockQuantity > 0 ? '${widget.item.stockQuantity}' : '');
  String _search = '';
  String? _error;

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  void _save() {
    final productId = _productId;
    final quantity = double.tryParse(_quantity.text.trim()) ?? 0;
    if (productId == null) {
      setState(() => _error = tr('اختر الصنف المرتبط.'));
    } else if (!quantity.isFinite || quantity <= 0) {
      setState(() => _error = tr('كمية الخصم يجب أن تكون أكبر من صفر.'));
    } else {
      Navigator.pop(context, (productId: productId, quantity: quantity));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final p in widget.products)
        if (p.id == _productId || p.name.contains(_search)) p,
    ];
    return AlertDialog(
      title: Text(tr('خصم المخزون: {p0}', {'p0': widget.item.name})),
      content: SizedBox(
        width: 420,
        height: 380,
        child: Column(
          children: [
            TextField(
              decoration: InputDecoration(
                hintText: tr('بحث عن صنف...'),
                prefixIcon: const Icon(PhosphorIconsBold.magnifyingGlass,
                    size: IconScale.action),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            Expanded(
              child: RadioGroup<int>(
                groupValue: _productId,
                onChanged: (v) => setState(() => _productId = v),
                child: ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (_, i) => RadioListTile<int>(
                    dense: true,
                    value: shown[i].id,
                    title: Text(shown[i].name),
                  ),
                ),
              ),
            ),
            TextField(
              controller: _quantity,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: tr('الكمية المخصومة لكل إضافة (بالوحدة الأساسية)'),
                errorText: _error,
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.item.linkedProductId != null)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, (productId: null, quantity: 0.0)),
            child: Text(tr('فك الربط')),
          ),
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(tr('إلغاء'))),
        FilledButton(onPressed: _save, child: Text(tr('حفظ'))),
      ],
    );
  }
}
