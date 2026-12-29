import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/combo_setup.dart';
import '../../services/admin_commands/remote_command_changes.dart'
    show remoteCommandsEpochProvider;
import '../../services/network_service.dart';
import '../repositories/combo_repository.dart';
import '../repositories/product_routing_repository.dart';
import 'providers.dart';

final comboRepositoryProvider = Provider<ComboRepository>((ref) =>
    ComboRepository(
      ref.watch(databaseProvider),
      actorId: ref.watch(authProvider).user?.id ?? 0,
      viaHost: NetworkService.instance.isClient,
    ));

final productRoutingRepositoryProvider = Provider<ProductRoutingRepository>(
    (ref) => ProductRoutingRepository(
          ref.watch(databaseProvider),
          actorId: ref.watch(authProvider).user?.id ?? 0,
          viaHost: NetworkService.instance.isClient,
        ));

final comboSetupProvider = FutureProvider.autoDispose
    .family<List<ComboSetupGroup>, int>((ref, productId) =>
        ref.watch(comboRepositoryProvider).setupOf(productId));

final productRoutingProvider = FutureProvider.autoDispose
    .family<ProductRouting, int>((ref, productId) =>
        ref.watch(productRoutingRepositoryProvider).routingOf(productId));

/// ما لا يُباع في قناةٍ من الفرع الفعّال؛ يُخفى من قوائم البيع.
final unavailableProductsProvider = FutureProvider.autoDispose
    .family<Set<int>, String>((ref, channel) async {
  ref.watch(remoteCommandsEpochProvider);
  final branch = await ref.watch(branchRepositoryProvider).getActiveBranch();
  return ref
      .watch(productRoutingRepositoryProvider)
      .unavailable(branchId: branch?.id, channel: channel);
});
