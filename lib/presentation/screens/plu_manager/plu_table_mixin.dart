part of '../plu_manager_screen.dart';

mixin _PluTableMixin on ConsumerState<PluManagerScreen> {
  // Abstract members satisfied by _PluManagerScreenState
  Map<int, TextEditingController> get _pluControllers;
  Future<void> _savePlu(Product product, String pluText);
  Future<void> _clearPlu(Product product);
  Future<void> _toggleWeight(Product product, bool isWeight);

  // ═══════════════════════════════════════════════════════════════════
  // PRODUCT TABLE
  // ═══════════════════════════════════════════════════════════════════
  Widget _buildProductTable(List<Product> products) {
    if (products.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              PhosphorIconsBold.magnifyingGlass,
              size: IconScale.illustration,
              color: context.picposMuted.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 12),
             Text(
              tr('لا توجد نتائج'),
              style: TextStyle(fontSize: FontScale.title, color: context.picposMuted),
            ),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.picposHairline.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.05),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child:  Row(
              children: [
                const SizedBox(width: 50, child: Text('#', style: TextStyle(fontWeight: FontWeight.bold, fontSize: FontScale.caption))),
                Expanded(flex: 3, child: Text(tr('اسم المنتج'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: FontScale.caption))),
                SizedBox(width: 100, child: Text(tr('الكود'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: FontScale.caption))),
                SizedBox(width: 80, child: Text(tr('السعر'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: FontScale.caption))),
                SizedBox(width: 60, child: Center(child: Text(tr('وزن'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: FontScale.caption)))),
                SizedBox(width: 130, child: Text(tr('رقم PLU'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: FontScale.caption))),
                SizedBox(width: 80, child: Center(child: Text(tr('إجراءات'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: FontScale.caption)))),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              itemCount: products.length,
              itemBuilder: (ctx, i) => _buildProductRow(products[i], i),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.03),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(12)),
            ),
            child: Row(
              children: [
                Text(tr('إجمالي: {p0} صنف', {'p0': products.length}), style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted)),
                const SizedBox(width: 16),
                Text('مُعيّن PLU: ${products.where((p) => p.scalePluNumber != null).length}', style: const TextStyle(fontSize: FontScale.caption, color: AppColors.success)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductRow(Product product, int index) {
    final hasPlu = product.scalePluNumber != null;
    final controller = _pluControllers[product.id] ??= TextEditingController(
      text: product.scalePluNumber?.toString() ?? '',
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: index.isEven ? Colors.transparent : context.picposField.withValues(alpha: 0.5),
        border: hasPlu ? const Border(right: BorderSide(color: AppColors.success, width: 3)) : null,
      ),
      child: Row(
        children: [
          SizedBox(width: 50, child: Text('${index + 1}', style: TextStyle(fontSize: FontScale.caption, color: context.picposMuted))),
          Expanded(
            flex: 3,
            child: Row(
              children: [
                if (product.isSoldByWeight)
                  const Padding(
                    padding: EdgeInsetsDirectional.only(end: 4),
                    child: Icon(PhosphorIconsBold.scales, size: IconScale.compact, color: AppColors.warning),
                  ),
                Expanded(
                  child: Text(product.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: FontScale.bodySmall), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
          SizedBox(width: 100, child: Text(product.code, style: TextStyle(fontSize: FontScale.caption, fontFamily: AppTypography.mono, color: context.picposMuted))),
          SizedBox(width: 80, child: Text(product.salePrice.toStringAsFixed(AppConstants.decimalPlaces), style: const TextStyle(fontSize: FontScale.caption, fontWeight: FontWeight.w600))),
          SizedBox(
            width: 60,
            child: Center(
              child: Switch(
                value: product.isSoldByWeight,
                onChanged: (v) => _toggleWeight(product, v),
                activeThumbColor: AppColors.warning,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
          SizedBox(
            width: 130,
            child: TextField(
              controller: controller,
              decoration: InputDecoration(
                hintText: tr('أدخل PLU'),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                suffixIcon: hasPlu ? const Icon(PhosphorIconsBold.checkCircle, color: AppColors.success, size: IconScale.small) : null,
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: const TextStyle(fontSize: FontScale.bodySmall, fontFamily: AppTypography.mono, fontWeight: FontWeight.bold),
              onSubmitted: (v) => _savePlu(product, v),
            ),
          ),
          SizedBox(
            width: 80,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  icon: const Icon(PhosphorIconsBold.floppyDisk, size: IconScale.small),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => _savePlu(product, controller.text),
                  tooltip: tr('حفظ PLU'),
                  color: AppColors.primary,
                ),
                IconButton(
                  icon: const Icon(PhosphorIconsBold.trash, size: IconScale.small),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  onPressed: () => _clearPlu(product),
                  tooltip: tr('حذف PLU'),
                  color: AppColors.error,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
