import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/combo_providers.dart';
import 'cart_controller.dart';

/// الممنوعُ بيعُه في قناة السلّة الحاليّة من هذا الفرع.
final posUnavailableProductsProvider = Provider.autoDispose<Set<int>>((ref) {
  final channel =
      ref.watch(cartControllerProvider.select((s) => s.priceChannel));
  return ref.watch(unavailableProductsProvider(channel)).value ?? const {};
});
