// مزوّدُ «قيد الطريق» لكلّ صنف في مستودعٍ مصدر — استعلامٌ مجمَّعٌ واحد.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/in_transit_stock_repository.dart';
import 'providers.dart' show databaseProvider;

/// `productId → كمّيةٌ قيدَ الطريق` من المستودع المصدر (`null` = الكلّ).
final inTransitByProductProvider = FutureProvider.autoDispose
    .family<Map<int, double>, int?>(
      (ref, warehouseId) => loadInTransitByProduct(
        ref.watch(databaseProvider),
        warehouseId: warehouseId,
      ),
    );
