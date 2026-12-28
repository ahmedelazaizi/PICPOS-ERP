// بطاقةُ صنفٍ في `PosCatalog`، وألوانُه. لا تعرف أيَّ شاشةٍ تعرضها.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:picpos_erp/core/i18n/tr.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/readable_colors.dart';
import '../../../../core/utils/number_utils.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../picpos_shell/picpos_surface.dart';

/// شبكةُ البطاقات؛ أطولُ قليلاً حين تحمل سطرَ الكمّية المتوفّرة.
SliverGridDelegate posCatalogGridDelegate({bool withStock = false}) =>
    SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 190,
      mainAxisExtent: withStock ? 124 : 108,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
    );

/// ألوانُ هويّة الشاشة المضيفة؛ والأسطحُ والنصوصُ من الثيم.
class PosCatalogColors {
  const PosCatalogColors({
    required this.selectedFill,
    required this.onSelected,
    required this.accent,
    required this.accentFill,
    required this.danger,
  });

  final Color selectedFill;
  final Color onSelected;
  final Color accent;
  final Color accentFill;
  final Color danger;
}

/// صورتُه أو أيقونةُ مجموعته، واسمُه، وسطرُ وصفٍ، وسعرُه، ونفادُه.
class PosCatalogCard extends ConsumerWidget {
  const PosCatalogCard({
    super.key,
    required this.product,
    required this.price,
    required this.colors,
    required this.onTap,
    this.icon = PhosphorIconsBold.package,
    this.caption,
    this.unit,
    this.stock,
    this.corner,
  });

  final ProductEntity product;
  final double price;
  final PosCatalogColors colors;
  final VoidCallback onTap;
  final IconData icon;

  /// محطّةُ التحضير أو المجموعة، بحسب ما تمرّره الشاشة.
  final String? caption;

  /// اسمُ وحدة البيع.
  final String? unit;

  /// الكمّيةُ المتوفّرة: نفادٌ أحمر، وانخفاضٌ عن الحدِّ كهرمانيّ.
  final double? stock;

  /// زرٌّ صغيرٌ في زاوية البطاقة (المفضّلة).
  final Widget? corner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showImages =
        ref.watch(showProductImagesProvider).asData?.value ?? true;
    final oversell = ref.watch(enableNegativeSalesProvider).value ?? false;
    final soldOut = product.isOutOfStock && !oversell;
    final image = showImages ? product.imageData : null;
    final placeholder =
        Icon(icon, size: IconScale.small, color: colors.accent);
    return Material(
      key: Key('catalog_product_${product.id}'),
      color: soldOut ? context.picposField : context.picposCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: context.picposHairline),
      ),
      child: InkWell(
        // نافدٌ ممنوعٌ بيعُه: السلّةُ ترفضه بصمت، فلا يُنقَر.
        onTap: soldOut ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: colors.accentFill,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: image != null && image.isNotEmpty
                        ? Image.memory(
                            image,
                            fit: BoxFit.cover,
                            cacheWidth: 56,
                            errorBuilder: (_, _, _) => placeholder,
                          )
                        : placeholder,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      soldOut
                          ? tr('نفد')
                          : [
                              ?unit,
                              ?caption,
                              if (product.isSoldByWeight) tr('بالوزن'),
                            ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: FontScale.micro,
                        fontWeight: soldOut ? FontWeight.w800 : null,
                        color: soldOut ? colors.danger : context.picposMuted,
                      ),
                    ),
                  ),
                  ?corner,
                ],
              ),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: FontScale.bodySmall,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color:
                          soldOut ? context.picposMuted : context.picposText,
                    ),
                  ),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text:
                              price.toStringAsFixed(AppConstants.decimalPlaces)),
                      TextSpan(
                        text: ' ${AppConstants.currencySymbolEn}',
                        style: const TextStyle(
                            fontSize: FontScale.micro,
                            fontWeight: FontWeight.w600),
                      ),
                    ]),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontSize: FontScale.title,
                      fontWeight: FontWeight.w800,
                      color: context.picposText,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              if (stock != null) _stockLine(context, stock!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stockLine(BuildContext context, double quantity) {
    final color = quantity <= 0
        ? colors.danger
        : quantity <= product.minStock
            ? readableOn(context, AppColors.warning)
            : readableOn(context, AppColors.success);
    return Text(
      '● ${tr('{p0} متوفر', {'p0': NumberUtils.formatQuantity(quantity)})}',
      key: Key('catalog_stock_${product.id}'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
          fontSize: FontScale.micro,
          fontWeight: FontWeight.w700,
          color: color),
    );
  }
}
