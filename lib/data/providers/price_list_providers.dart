import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/product_entity.dart';
import '../../domain/models/price_list_admin.dart';
import '../../domain/repositories/price_lists_repository.dart';
import '../../services/network_service.dart';
import '../repositories/price_lists_repository_impl.dart';
import 'providers.dart';

final priceListsRepositoryProvider = Provider<IPriceListsRepository>((ref) {
  return PriceListsRepositoryImpl(
    ref.watch(databaseProvider),
    actorId: ref.watch(authProvider).user?.id ?? 0,
    viaHost: NetworkService.instance.isClient,
  );
});

final priceListsProvider = FutureProvider.autoDispose<List<PriceListSummary>>(
    (ref) => ref.watch(priceListsRepositoryProvider).lists());

final priceListItemsProvider = FutureProvider.autoDispose
    .family<List<PriceListLine>, int>(
        (ref, listId) => ref.watch(priceListsRepositoryProvider).items(listId));

/// أسماءُ الفروع غير المحذوفة بمعرّفاتها.
final priceListBranchesProvider = FutureProvider<Map<int, String>>((ref) async {
  final branches = await ref.watch(allBranchesProvider.future);
  return {
    for (final b in branches)
      if (b.deletedAt == null) b.id: b.name,
  };
});

/// الأصنافُ التي يمكن تسعيرُها.
final priceListProductsProvider =
    StreamProvider.autoDispose<List<ProductEntity>>((ref) => ref
        .watch(productRepositoryProvider)
        .watchAllProducts()
        .map((all) => [for (final p in all) if (p.isActive) p]));
