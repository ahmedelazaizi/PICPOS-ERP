// بحثُ قائمة البيع: بالاسم أو الرقم أو الباركود، والباركودِ البديل، في كلّ
// المجموعات.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/product_entity.dart';
import 'providers.dart';

final _alternateBarcodesProvider = FutureProvider.autoDispose(
    (ref) => ref.watch(productRepositoryProvider).getAllProductBarcodes());

/// أكثرُ ما يُضاف من مطابقات الباركود البديل.
const int _maxAlternates = 30;

final posCatalogSearchProvider = FutureProvider.autoDispose
    .family<List<ProductEntity>, String>((ref, query) async {
  final found = await ref.watch(
      posGridProductsProvider((search: query, selectedCategoryId: null))
          .future);
  final raw = query.trim().toLowerCase();
  final known = {for (final p in found) p.id};
  final alternates = {
    for (final b in await ref.watch(_alternateBarcodesProvider.future))
      if (b.barcode.toLowerCase().contains(raw) && !known.contains(b.productId))
        b.productId,
  };
  final repo = ref.read(productRepositoryProvider);
  final extra = [
    for (final id in alternates.take(_maxAlternates))
      await repo.getProductById(id),
  ];
  return [...found, ...extra.nonNulls];
});
