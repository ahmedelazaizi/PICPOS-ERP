import 'package:flutter/material.dart';
import 'package:picpos_ui/picpos_ui.dart';

class SaleProductGrid extends StatelessWidget {
  const SaleProductGrid({
    super.key,
    required this.products,
    required this.quantities,
    required this.formatMoney,
    required this.onAdd,
    required this.onRefresh,
  });
  final List<Map<String, Object?>> products;
  final Map<int, String> quantities;
  final String Function(Object?) formatMoney;
  final ValueChanged<Map<String, Object?>>? onAdd;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: GridView.builder(
        key: const PageStorageKey('quickSale.products'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsetsDirectional.all(PicPosSpacing.md),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: scale > 1 ? 220 : 168,
          mainAxisExtent: picposTileExtent(context),
          mainAxisSpacing: PicPosSpacing.sm,
          crossAxisSpacing: PicPosSpacing.sm,
        ),
        itemCount: products.length,
        itemBuilder: (context, index) {
          final product = products[index];
          final quantity = quantities[product['id']];
          return PicPosItemTile(
            key: ValueKey('product-${product['id']}'),
            title: '${product['name']}',
            price: formatMoney(product['salePrice']),
            quantity: quantity,
            selected: quantity != null,
            onTap: onAdd == null ? null : () => onAdd!(product),
          );
        },
      ),
    );
  }
}
