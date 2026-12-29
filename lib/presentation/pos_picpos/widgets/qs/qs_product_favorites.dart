// مفضّلةُ البيع السريع — لكلِّ مستخدم بمفتاح إعداد `pos_favorites_u<id>`.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../../../core/i18n/tr.dart';
import '../../../../core/design_system/type_scale.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/readable_colors.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/product_entity.dart';
import '../../../picpos_shell/picpos_surface.dart';
import '../../../pos/logic/pos_catalog_rules.dart';
import '../../../pos/providers/pos_unavailable_products.dart';
import '../../../pos/widgets/catalog/pos_catalog.dart';

String qsFavoritesKey(int userId) => 'pos_favorites_u$userId';

Set<int> _parse(String? raw) => {
      for (final part in (raw ?? '').split(','))
        if (int.tryParse(part.trim()) case final id?) id,
    };

/// أرقامُ أصنافِ مفضّلةِ المستخدم الحالي.
final qsFavoritesProvider = FutureProvider.autoDispose<Set<int>>((ref) async {
  final userId = ref.watch(authProvider.select((a) => a.user?.id));
  if (userId == null) return const {};
  return _parse(await ref
      .watch(settingsRepositoryProvider)
      .getSetting(qsFavoritesKey(userId)));
});

Future<void> toggleQsFavorite(WidgetRef ref, int productId) async {
  final userId = ref.read(authProvider).user?.id;
  if (userId == null) return;
  final settings = ref.read(settingsRepositoryProvider);
  final key = qsFavoritesKey(userId);
  final ids = _parse(await settings.getSetting(key));
  if (!ids.remove(productId)) ids.add(productId);
  await settings.saveSetting(key, ids.join(','));
  ref.invalidate(qsFavoritesProvider);
}

/// نجمةُ البطاقة.
class QsFavoriteStar extends ConsumerWidget {
  const QsFavoriteStar(
      {super.key, required this.productId, required this.favorite});

  final int productId;
  final bool favorite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Tooltip(
      message: favorite ? tr('إزالة من المفضلة') : tr('إضافة إلى المفضلة'),
      child: InkWell(
        key: Key('qs_favorite_$productId'),
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(12),
        onTap: () => toggleQsFavorite(ref, productId),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            favorite ? PhosphorIconsFill.star : PhosphorIconsBold.star,
            size: IconScale.compact,
            color: favorite
                ? readableOn(context, AppColors.warning)
                : context.picposMuted,
          ),
        ),
      ),
    );
  }
}

final _favoriteProductsProvider =
    FutureProvider.autoDispose<List<ProductEntity>>((ref) async {
  final ids = await ref.watch(qsFavoritesProvider.future);
  final products = ref.watch(productRepositoryProvider);
  final found = [for (final id in ids) await products.getProductById(id)];
  return [
    for (final p in found.nonNulls)
      if (p.isActive) p,
  ]..sort((a, b) => a.name.compareTo(b.name));
});

/// أصنافُ المفضّلة، مرشَّحةً بنصِّ البحث، دون مجموعاتٍ مخفيّة.
class QsFavoritesGrid extends ConsumerWidget {
  const QsFavoritesGrid({super.key, required this.query, required this.card});

  final String query;
  final Widget Function(ProductEntity) card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(visibleCategoriesProvider).value ?? const [];
    final shown = {for (final c in posCatalogGroups(categories)) c.id};
    final hidden = {
      for (final c in categories)
        if (!shown.contains(c.id)) c.id,
    };
    final needle = query.trim().toLowerCase();
    final unavailable = ref.watch(posUnavailableProductsProvider);
    final products = [
      for (final p
          in ref.watch(_favoriteProductsProvider).value ??
              const <ProductEntity>[])
        if (!unavailable.contains(p.id) &&
            !hidden.contains(p.categoryId) &&
            p.name.toLowerCase().contains(needle))
          p,
    ];
    if (products.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            tr('لا مفضلة بعد — اضغط النجمة على بطاقة الصنف'),
            textAlign: TextAlign.center,
            style: TextStyle(color: context.picposMuted),
          ),
        ),
      );
    }
    return GridView.builder(
      key: const Key('qs_favorites_grid'),
      padding: const EdgeInsets.all(8),
      gridDelegate: posCatalogGridDelegate(withStock: true),
      itemCount: products.length,
      itemBuilder: (_, i) => card(products[i]),
    );
  }
}
