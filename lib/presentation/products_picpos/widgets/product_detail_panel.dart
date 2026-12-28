// لوحةُ الصنف المختار (B1 · `05-items-B.html`): أرقامُه وبياناتُه التي خرجت من
// الجدول، وأفعالُه الأربعة (تعديل · باركود · استثناء من قفل التصنيف · حذف).
//
// كلُّ رقمٍ يمرّ بنفس خليّته المحروسة، فالحجبُ لا يختلف بين الجدول واللوحة.
part of 'products_table_picpos.dart';

/// زرار استثناء الصنف من قفل التصنيف — محروس بـ`products_lock`.
///
/// كتابة حقيقية (`updateProduct`)، فالحارس بتجاوز مدير مش إخفاء: الاستثناء
/// حالة بتحصل تحت ضغط الشغل والمدير موجود، ومنعها نهائياً بيوقف بيع أصناف
/// شرعية. `onGranted` متمرَّر صراحة (درس `f8d3fa9`).
@visibleForTesting
Widget buildProductLockButton({
  required bool isLocked,
  required VoidCallback onToggle,
}) {
  return PermissionGuard(
    permission: PermissionCodes.productsLock,
    allowManagerOverride: true,
    actionName: isLocked ? tr('إلغاء استثناء الصنف') : tr('استثناء الصنف من قفل التصنيف'),
    onGranted: onToggle,
    child: OutlinedButton.icon(
      key: const Key('product-lock'),
      onPressed: onToggle,
      icon: Icon(
        isLocked ? PhosphorIconsBold.lockOpen : PhosphorIconsBold.lock,
        size: IconScale.compact,
      ),
      label: Text(
        isLocked ? tr('إلغاء الاستثناء') : tr('استثناء من قفل التصنيف'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
  );
}

/// زرار حذف الصنف — محروس بـ`products_delete` بموافقة مدير.
@visibleForTesting
Widget buildProductDeleteButton(
  BuildContext context, {
  required VoidCallback onDelete,
}) {
  return PermissionGuard(
    permission: PermissionCodes.productsDelete,
    allowManagerOverride: true,
    actionName: tr('حذف صنف'),
    onGranted: onDelete,
    child: OutlinedButton.icon(
      key: const Key('product-delete'),
      style: PicPosButtonStyles.dangerOutlined(context),
      onPressed: onDelete,
      icon: const Icon(PhosphorIconsBold.trash, size: IconScale.compact),
      label: Text(tr('حذف')),
    ),
  );
}

class ProductDetailPanel extends ConsumerWidget {
  const ProductDetailPanel({super.key, required this.product});

  /// `null` = لا صنفَ مختار.
  final ProductEntity? product;

  /// عرضُ خليّة القيمة في أسطر اللوحة.
  static const double _valueWidth = 170;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = product;
    if (p == null) {
      return PicPosDetailPanel(
        title: '',
        empty: PicPosEmptyState(
          icon: PhosphorIconsBold.package,
          title: tr('إدارة المنتجات والتسعير'),
        ),
        children: const [],
      );
    }

    final categoryMap = ref.watch(categoryNameMapProvider);
    final warehouseMap = ref.watch(warehouseNameMapProvider);
    final lockedCategoryIds = ref.watch(lockedCategoryIdsProvider);
    final avgCost = ref.watch(weightedAverageCostProvider.select((async) {
      return async.when(
        data: (m) => (loading: false, value: m[p.id]),
        loading: () => (loading: true, value: null),
        error: (_, _) => (loading: false, value: null),
      );
    }));

    return PicPosDetailPanel(
      key: ValueKey('product-panel-${p.id}'),
      title: p.name,
      subtitle: '${p.code} · ${p.barcode ?? '-'}',
      tags: [_StatusBadge(product: p, lockedCategoryIds: lockedCategoryIds)],
      actions: [
        // السطرُ الأخيرُ («حذف») يُزاح عن زرّ المساعد العائم.
        PicPosWideAction(
          BPanelActions(
            actions: [
              OutlinedButton.icon(
                key: const Key('product-edit'),
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => ProductEditDialog(product: p),
                ),
                icon: const Icon(
                  PhosphorIconsBold.pencil,
                  size: IconScale.compact,
                ),
                label: Text(tr('تعديل'), maxLines: 1),
              ),
              OutlinedButton.icon(
                key: const Key('product-barcode'),
                onPressed: () => BarcodePrintDialog.show(context, p),
                icon: const Icon(
                  PhosphorIconsBold.barcode,
                  size: IconScale.compact,
                ),
                label: Text(
                  tr('طباعة الباركود'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              PicPosWideAction(
                buildProductLockButton(
                  isLocked: p.isLocked,
                  onToggle: () => _toggleLock(context, ref, p),
                ),
              ),
              PicPosWideAction(
                buildProductDeleteButton(
                  context,
                  onDelete: () => showDialog(
                    context: context,
                    builder: (_) => ProductDeleteDialog(product: p),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
      children: [
        PicPosLedgerLines(
          lines: [
            PicPosLedgerLine(
              tr('التكلفة'),
              '',
              child: buildProductCostPriceCell(
                costPrice: p.costPrice,
                width: _valueWidth,
              ),
            ),
            PicPosLedgerLine(
              tr('متوسط التكلفة'),
              '',
              child: buildProductAvgCostCell(
                loading: avgCost.loading,
                value: avgCost.value,
                product: p,
                width: _valueWidth,
              ),
            ),
            PicPosLedgerLine(
              tr('سعر البيع'),
              '',
              child: buildProductSalePriceCell(
                salePrice: p.salePrice,
                width: _valueWidth,
              ),
            ),
            PicPosLedgerLine(
              tr('الهامش'),
              '',
              child: buildProductMarginCell(
                salePrice: p.salePrice,
                costPrice: p.costPrice,
                width: _valueWidth - 16,
              ),
            ),
          ],
        ),
        PicPosPanelSection(tr('البيانات')),
        PicPosLedgerLines(
          lines: [
            PicPosLedgerLine(tr('التصنيف'), categoryMap[p.categoryId] ?? '-'),
            PicPosLedgerLine(
              tr('نوع الصنف'),
              _productTypeLabel(p.productType),
            ),
            // ‏«الوحدة» = **كيف يُباع الصنف** لا وحدةُ التعبئة — راجع
            // `picposSaleUnitLabel`: لا وحدةَ أساسيّةً على `ProductEntity`،
            // و`product_units` جدولٌ منفصلٌ يعني استعلاماً لكلّ صفّ.
            PicPosLedgerLine(
              tr('الوحدة'),
              picposSaleUnitLabel(isSoldByWeight: p.isSoldByWeight),
            ),
            PicPosLedgerLine(tr('المخزن'), warehouseMap[p.warehouseId] ?? '-'),
            PicPosLedgerLine(
              tr('الرصيد'),
              '',
              child: buildProductStockCell(
                currentStock: p.currentStock,
                minStock: p.minStock,
                width: _valueWidth,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _toggleLock(
    BuildContext context,
    WidgetRef ref,
    ProductEntity product,
  ) async {
    final updated = product.copyWith(isLocked: !product.isLocked);
    final success = await ref
        .read(productsControllerProvider.notifier)
        .updateProduct(updated);
    if (context.mounted && success) {
      AppToast.show(
        context,
        !product.isLocked
            ? tr('تم استثناء الصنف - سيظهر في البيع السريع حتى لو التصنيف مقفل')
            : tr('تم إلغاء الاستثناء - الصنف يتبع حالة التصنيف'),
        type: ToastType.warning,
      );
    }
  }
}

String _productTypeLabel(String type) => switch (type) {
  'raw_material' => tr('خامة'),
  'finished_goods' => tr('منتج تام'),
  'service' => tr('خدمة'),
  _ => tr('عام'),
};
