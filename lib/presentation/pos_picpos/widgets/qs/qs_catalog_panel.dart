import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/permissions/permission_codes.dart';
import '../../../../core/theme/readable_colors.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../pos/logic/pos_catalog_rules.dart';
import '../../../pos/providers/pos_controller.dart';
import '../../../pos/widgets/catalog/pos_catalog.dart';
import '../../../pos/widgets/pos_product_search_field.dart';
import '../../../pos/widgets/pos_scale_input.dart';
import '../../../pos/widgets/product_grid.dart';
import '../../../pos/widgets/product_pricing_inquiry.dart';
import '../../../widgets/permission_guard.dart';
import '../picpos_pos_text.dart';
import 'qs_product_favorites.dart';
import 'qs_stock_alert.dart';
import 'qs_tokens.dart';

/// عمودُ «الأصناف السريعة»: البحثُ بالاسم، واستعلامُ السعر والمفضّلة، ثم
/// الكتالوجُ المشترك [PosCatalog] (المجموعاتُ فوق البطاقات بلا «الكل»).
///
/// حقلُ المسح يرسمه عمودُ الوسط. و`ProductGrid` يبقى لإعادة الترتيب وطيِّ
/// الشبكة من «⋯»، ولتركيبٍ لا مجموعاتِ فيه.
class QsCatalogPanel extends ConsumerStatefulWidget {
  final TextEditingController barcodeController;
  final FocusNode barcodeFocus;
  final Function(String) onSearchBarcode;
  final Function(ProductEntity) onProductTap;

  /// إعادةُ التركيز للماسح بعد إغلاق حوار.
  final VoidCallback onOffersClosed;

  const QsCatalogPanel({
    super.key,
    required this.barcodeController,
    required this.barcodeFocus,
    required this.onSearchBarcode,
    required this.onProductTap,
    required this.onOffersClosed,
  });

  @override
  ConsumerState<QsCatalogPanel> createState() => _QsCatalogPanelState();
}

class _QsCatalogPanelState extends ConsumerState<QsCatalogPanel> {
  bool _favoritesOnly = false;
  bool _classicGrid = false;

  @override
  Widget build(BuildContext context) {
    final showSearch = ref.watch(showSearchInPOSProvider).value ?? true;
    final showInquiry =
        ref.watch(showPricingInquiryInPOSProvider).asData?.value ?? true;

    return Container(
      decoration: BoxDecoration(
        color: context.picposCard,
        border: Border.all(color: context.picposHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(10, 4, 2, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(tr('الأصناف السريعة'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PicPosText.v(context, 14)),
                ),
                _moreMenu(),
              ],
            ),
          ),
          if (showSearch)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: PosProductSearchField(height: 40),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
            child: Row(
              children: [
                if (showInquiry) ...[
                  Flexible(
                    child: _action(
                      key: const Key('qs_price_inquiry'),
                      icon: PhosphorIconsBold.tag,
                      label: tr('استعلام السعر'),
                      onPressed: () async {
                        await showProductPricingInquiry(context);
                        widget.onOffersClosed();
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: _action(
                    key: const Key('qs_favorites_toggle'),
                    icon: _favoritesOnly
                        ? PhosphorIconsFill.star
                        : PhosphorIconsBold.star,
                    label: tr('المفضلة'),
                    selected: _favoritesOnly,
                    onPressed: () =>
                        setState(() => _favoritesOnly = !_favoritesOnly),
                  ),
                ),
              ],
            ),
          ),
          const PosScaleInput(),
          Expanded(
            child: PermissionGuard(
              permission: PermissionCodes.posAddProduct,
              allowManagerOverride: true,
              actionName: tr('إضافة صنف للسلة'),
              child: _products(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _moreMenu() => PopupMenuButton<bool>(
        key: const Key('qs_catalog_more'),
        tooltip: tr('خيارات الأصناف'),
        padding: EdgeInsets.zero,
        iconSize: IconScale.small,
        icon: Icon(PhosphorIconsBold.dotsThree, color: context.picposText),
        onSelected: (value) => setState(() {
          _classicGrid = value;
          _favoritesOnly = false;
        }),
        itemBuilder: (_) => [
          CheckedPopupMenuItem(
            value: !_classicGrid,
            checked: _classicGrid,
            child: Text(tr('شبكة إعادة الترتيب والطي')),
          ),
        ],
      );

  Widget _action({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
    bool selected = false,
  }) {
    final qs = QsTokens.of(context);
    return OutlinedButton.icon(
      key: key,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: context.picposText,
        backgroundColor: selected ? qs.blue.withValues(alpha: 0.14) : null,
        side: BorderSide(color: selected ? qs.blue : context.picposHairline),
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: Icon(icon, size: IconScale.compact),
      // على النصّ لا على نمط الزرّ: هناك يحلّ محلَّ نمط السمة فيضيع خطُّها.
      label: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: PicPosText.v(context, 11)),
    );
  }

  Widget _products() {
    final categories = ref.watch(visibleCategoriesProvider);
    if (!_favoritesOnly) {
      if (categories.isLoading && categories.value == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (_classicGrid ||
          posCatalogGroups(categories.value ?? const []).isEmpty) {
        return ProductGrid(
          onProductTap: widget.onProductTap,
          showInlineSearch: false,
        );
      }
    }

    final qs = QsTokens.of(context);
    final colors = PosCatalogColors(
      selectedFill: qs.navy,
      onSelected: Colors.white,
      accent: readableOn(context, qs.blue),
      accentFill: qs.blue.withValues(alpha: 0.10),
      danger: readableOn(context, qs.red),
    );
    final units =
        ref.watch(baseUnitNamesProvider).asData?.value ?? const <int, String>{};
    final stock = ref.watch(qsWarehouseStockProvider);
    final favorites =
        ref.watch(qsFavoritesProvider).asData?.value ?? const <int>{};

    double? stockOf(ProductEntity p) =>
        p.trackInventory ? qsAvailableStock(stock, p) : null;
    Widget star(ProductEntity p) =>
        QsFavoriteStar(productId: p.id, favorite: favorites.contains(p.id));

    if (_favoritesOnly) {
      final oversell = ref.watch(enableNegativeSalesProvider).value ?? false;
      return QsFavoritesGrid(
        query: ref.watch(posControllerProvider.select((s) => s.searchQuery)),
        card: (p) => PosCatalogCard(
          product: p,
          price: p.salePrice,
          colors: colors,
          unit: units[p.id],
          stock: stockOf(p),
          corner: star(p),
          onTap: p.isOutOfStock && !oversell
              ? () {}
              : () => widget.onProductTap(p),
        ),
      );
    }
    return PosCatalog(
      onProductTap: widget.onProductTap,
      colors: colors,
      defaultGroupKey: 'pos_quick_sale_default_group',
      unitOf: (p) => units[p.id],
      stockOf: stockOf,
      cornerOf: star,
    );
  }
}
