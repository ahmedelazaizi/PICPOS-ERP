// المخزنُ الذي يُعبّأ لصنفٍ جديد (WHDEF): يُحدَّد من إعدادات البيع السريع بدلَ
// أن يُسأل المستخدمُ عنه مع كلِّ صنف.
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/sync/mirror_settings_keys.dart';
import 'providers.dart';

/// المخازنُ المسموحةُ للمستخدم، والمعبَّأُ منها (`null` = لا مخزنَ مسموحاً).
typedef DefaultItemWarehouse = ({List<Warehouse> warehouses, int? warehouseId});

/// إعدادُ الفرع ⇒ الإعدادُ العامّ ⇒ الرئيسيُّ المسموح (والوحيدُ يقوم مقامَه).
/// نفسُ أسبقيّةِ البيع السريع (`activeWarehouseIdProvider`) حتى يُكتب الرصيدُ
/// الافتتاحيُّ حيث يُباع؛ وأيُّ إعدادٍ يشير خارجَ المسموح يُتجاهل.
final defaultItemWarehouseProvider =
    Provider<Future<DefaultItemWarehouse> Function()>((ref) {
  return () async {
    final allowed = await ref.read(assignableWarehousesProvider(null).future);
    final branchId = await ref.read(activeBranchIdProvider.future);
    final settings = ref.read(settingsRepositoryProvider);
    for (final key in [
      if (branchId != null) '$kPosDefaultWarehouseBranchPrefix$branchId',
      kPosDefaultWarehouseId,
    ]) {
      final id = int.tryParse(await settings.getSetting(key) ?? '');
      if (allowed.any((w) => w.id == id)) {
        return (warehouses: allowed, warehouseId: id);
      }
    }
    return (warehouses: allowed, warehouseId: _mainOf(allowed, branchId));
  };
});

/// الرئيسيُّ أوّلاً، ومخزنُ فرعِ المستخدم قبل غيره، ثم الأقدم.
int? _mainOf(List<Warehouse> allowed, int? branchId) {
  int rank(Warehouse w) =>
      (w.isDefault ? 0 : 2) + (w.branchId == branchId ? 0 : 1);
  final sorted = [...allowed]
    ..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.id.compareTo(b.id);
    });
  return sorted.firstOrNull?.id;
}
