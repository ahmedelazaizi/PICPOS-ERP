import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/permissions/stock_read_access.dart';
import '../../../data/providers/providers.dart';
import '../../../data/providers/stock_read_scope_provider.dart';
import '../../../data/repositories/client_warehouse_locations_repository.dart';
import '../../../data/repositories/warehouse_locations_repository_impl.dart';
import '../../../domain/repositories/warehouse_locations_repository.dart';

/// الوضع المستقلّ: الـDAO المحلّيّ. وضعُ الخادم يُبدِّل هذا المزوّدَ بتنفيذٍ
/// يمرّ على المعترِض (P2b) دون مساس بالشاشات.
final warehouseLocationsRepositoryProvider =
    Provider<WarehouseLocationsRepository>((ref) {
      final local = DaoWarehouseLocationsRepository(ref.watch(databaseProvider));
      // Client/mirror hosts write through the server; standalone/server hosts
      // keep the local DAO.
      return ref.watch(isClientModeProvider)
          ? ClientWarehouseLocationsRepository(
              local,
              ref.watch(warehouseLocationsRemoteProvider),
            )
          : local;
    });

/// The server-facing seam of the client-mode repository (overridable in tests).
final warehouseLocationsRemoteProvider = Provider<WarehouseLocationsRemote>(
  (ref) => const InterceptorWarehouseLocationsRemote(),
);

/// المستودعاتُ كلُّها. يُعاد تحميلُها بـ`ref.invalidate` بعد كلّ كتابة.
///
/// SEC-4: مقصورةٌ على مستودعات نطاق المستخدم (فرعاً وتخصيصاً) — مستخدمُ فرعٍ
/// لا يرى مستودعَ فرعٍ آخر؛ ومدير النظام وصاحب النطاق الكلّيّ يرون الكلّ.
final warehousesListProvider = FutureProvider.autoDispose<List<Warehouse>>((
  ref,
) async {
  final all = await ref.watch(warehouseLocationsRepositoryProvider).warehouses();
  final readable = await ref.watch(readableStockWarehouseIdsProvider.future);
  return [
    for (final w in all)
      if (StockReadAccess.inScope(readable, w.id)) w,
  ];
});

final warehouseByIdProvider = FutureProvider.autoDispose
    .family<Warehouse?, int>((ref, id) async {
      final readable = await ref.watch(readableStockWarehouseIdsProvider.future);
      if (!StockReadAccess.inScope(readable, id)) return null;
      return ref.watch(warehouseLocationsRepositoryProvider).warehouse(id);
    });

final warehouseLocationTreeProvider = FutureProvider.autoDispose
    .family<List<WarehouseLocationNode>, int>(
      (ref, warehouseId) => ref
          .watch(warehouseLocationsRepositoryProvider)
          .locationTree(warehouseId),
    );

/// المواقعُ الفعّالةُ (بلا «بدون موقع») لقوائم اختيار الموقع، الأبُ قبل أبنائه.
final activeLocationChoicesProvider = FutureProvider.autoDispose
    .family<List<({int id, String label})>, int>((ref, warehouseId) async {
      final roots = await ref
          .watch(warehouseLocationsRepositoryProvider)
          .locationTree(warehouseId, activeOnly: true);
      final out = <({int id, String label})>[];
      void walk(WarehouseLocationNode n) {
        if (!n.isDefault) {
          final name = n.row['name'] as String?;
          out.add((
            id: n.id,
            label:
                '${'— ' * (n.depth - 1)}${n.code}'
                '${name == null || name.isEmpty ? '' : ' · $name'}',
          ));
        }
        n.children.forEach(walk);
      }

      roots.forEach(walk);
      return out;
    });

final warehouseLocationQuantitiesProvider = FutureProvider.autoDispose
    .family<Map<int, double>, int>(
      (ref, warehouseId) => ref
          .watch(warehouseLocationsRepositoryProvider)
          .locationQuantities(warehouseId),
    );

final warehouseSummaryProvider = FutureProvider.autoDispose
    .family<WarehouseSummary, int>(
      (ref, warehouseId) =>
          ref.watch(warehouseLocationsRepositoryProvider).summary(warehouseId),
    );

/// يُبطِل كلَّ ما يقرؤه المستودعُ ومواقعُه بعد كتابة.
void refreshWarehouseData(WidgetRef ref, [int? warehouseId]) {
  ref.invalidate(warehousesListProvider);
  if (warehouseId != null) {
    ref.invalidate(warehouseByIdProvider(warehouseId));
    ref.invalidate(warehouseLocationTreeProvider(warehouseId));
    ref.invalidate(warehouseLocationQuantitiesProvider(warehouseId));
    ref.invalidate(warehouseSummaryProvider(warehouseId));
  }
}
