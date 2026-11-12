import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/providers.dart';
import '../../../data/repositories/item_card_loader.dart';
import '../../../domain/models/item_card_data.dart';

/// معطياتُ بطاقة صنفٍ واحد (قراءةٌ فقط). null = الصنف غير موجود.
final itemCardDataProvider = FutureProvider.autoDispose
    .family<ItemCardData?, int>((ref, productId) async {
      final product = await ref
          .watch(productRepositoryProvider)
          .getProductById(productId);
      if (product == null) return null;
      return loadItemCardData(ref.watch(databaseProvider), product);
    });
