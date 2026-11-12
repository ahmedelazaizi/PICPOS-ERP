import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/providers.dart';
import '../../../services/client_write_interceptor.dart';
import '../../screens/inventory/inventory_notifier.dart';

// أعمدةُ «الموقع» في شاشة أرصدة المخزون: قراءةٌ بالاستعلام الواحد، وكتابةٌ عبر
// المعترِض في وضع العميل أو الـDAO المحلّي في غيره.

/// موقعٌ واحدٌ مخصَّصٌ للصنف في المستودع، مع رصيده من `location_stock`.
class LocationLabelEntry {
  const LocationLabelEntry({
    required this.locationId,
    required this.code,
    this.name,
    required this.isPrimary,
    required this.quantity,
  });

  final int locationId;
  final String code;
  final String? name;
  final bool isPrimary;
  final double quantity;
}

/// مواقعُ صنفٍ في مستودعٍ واحد، الرئيسيُّ أوّلاً. القائمةُ الفارغةُ = «بدون موقع».
class LocationLabel {
  const LocationLabel(this.entries);

  static const none = LocationLabel([]);

  final List<LocationLabelEntry> entries;

  bool get hasLocation => entries.isNotEmpty;
  LocationLabelEntry? get primary => entries.isEmpty ? null : entries.first;

  /// عددُ المواقع الأخرى غيرِ الرئيسيّ («+N»).
  int get extraCount => entries.isEmpty ? 0 : entries.length - 1;
}

/// استعلامٌ واحدٌ يجمع `product_locations` و`warehouse_locations` و`location_stock`
/// (مجموعُ الدفعات لكلّ موقع). موقعُ «بدون موقع» الافتراضيّ لا يُعدّ موقعاً.
Future<Map<int, LocationLabel>> loadProductLocationLabels(
  AppDatabase db,
  int warehouseId,
) async {
  final rows = await db
      .customSelect(
        'SELECT pl.product_id, pl.location_id, pl.is_primary, l.bin_code, '
        'l.name AS location_name, COALESCE(SUM(ls.quantity), 0) AS qty '
        'FROM product_locations pl '
        'JOIN warehouse_locations l ON l.id = pl.location_id '
        'AND l.deleted_at IS NULL AND l.is_default = 0 '
        'LEFT JOIN location_stock ls ON ls.product_id = pl.product_id '
        'AND ls.location_id = pl.location_id AND ls.deleted_at IS NULL '
        'WHERE pl.warehouse_id = ? AND pl.deleted_at IS NULL '
        'GROUP BY pl.id '
        'ORDER BY pl.product_id, pl.is_primary DESC, l.bin_code',
        variables: [Variable<int>(warehouseId)],
      )
      .get();
  final byProduct = <int, List<LocationLabelEntry>>{};
  for (final row in rows) {
    final d = row.data;
    byProduct
        .putIfAbsent((d['product_id'] as num).toInt(), () => [])
        .add(
          LocationLabelEntry(
            locationId: (d['location_id'] as num).toInt(),
            code: d['bin_code'] as String,
            name: d['location_name'] as String?,
            isPrimary: d['is_primary'] == 1,
            quantity: (d['qty'] as num).toDouble(),
          ),
        );
  }
  return {for (final e in byProduct.entries) e.key: LocationLabel(e.value)};
}

/// المستودعُ الذي يُعرض له العمود: المختارُ في الفلتر، وإلا المستودعُ النشط.
final locationColumnWarehouseIdProvider = Provider<int?>((ref) {
  final selected = ref.watch(
    inventoryNotifierProvider.select((s) => s.selectedWarehouseId),
  );
  return selected ?? ref.watch(activeWarehouseIdProvider).value;
});

/// productId → مواقعُه في المستودع. يُعاد تحميلُها بـ`ref.invalidate` بعد الحفظ.
final productLocationLabelsProvider = FutureProvider.autoDispose
    .family<Map<int, LocationLabel>, int>(
      (ref, warehouseId) =>
          loadProductLocationLabels(ref.watch(databaseProvider), warehouseId),
    );

/// موقعٌ للاختيار في نافذة التحديد (الأبُ قبل أبنائه، بلا «بدون موقع»).
typedef AssignableLocation = ({int id, String label});

final assignableLocationsProvider = FutureProvider.autoDispose
    .family<List<AssignableLocation>, int>((ref, warehouseId) async {
      final roots = await ref
          .watch(databaseProvider)
          .locationTree(warehouseId, activeOnly: true);
      final out = <AssignableLocation>[];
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

/// يستبدل مواقعَ صنفٍ في مستودعٍ: القائمةُ الفارغةُ تُفرِغ التخصيص.
typedef ProductLocationsSaver =
    Future<void> Function({
      required int productId,
      required int warehouseId,
      required List<({int locationId, bool isPrimary})> locations,
    });

/// وضعُ العميل/المرآة: الكتابةُ تمرّ على `PUT /api/products/<id>/locations`
/// عبر `ClientWriteInterceptor.assignProductLocations` (والمرآةُ تعود بالمزامنة)؛
/// وإلا فالـDAO المحلّيّ بنفس دلالات الخادم (غير الرئيسيّة أوّلاً ثم الرئيسيّ).
final productLocationsSaverProvider = Provider<ProductLocationsSaver>((ref) {
  final db = ref.watch(databaseProvider);
  return ({
    required int productId,
    required int warehouseId,
    required List<({int locationId, bool isPrimary})> locations,
  }) async {
    final routed = await ClientWriteInterceptor.assignProductLocations(
      productId: productId,
      warehouseId: warehouseId,
      locations: [
        for (final l in locations)
          {'locationId': l.locationId, 'isPrimary': l.isPrimary},
      ],
    );
    if (routed) return;
    await db.transaction(() async {
      final wanted = {for (final l in locations) l.locationId: l.isPrimary};
      for (final c in await db.productLocations(
        productId,
        warehouseId: warehouseId,
      )) {
        final id = (c['location_id'] as num).toInt();
        if (!wanted.containsKey(id)) {
          await db.unassignProductLocation(
            productId: productId,
            warehouseId: warehouseId,
            locationId: id,
          );
        }
      }
      if (wanted.isEmpty) return;
      final primary = wanted.entries
          .firstWhere((e) => e.value, orElse: () => wanted.entries.first)
          .key;
      for (final id in wanted.keys.where((k) => k != primary)) {
        await db.assignProductLocation(
          productId: productId,
          warehouseId: warehouseId,
          locationId: id,
          isPrimary: false,
        );
      }
      await db.assignProductLocation(
        productId: productId,
        warehouseId: warehouseId,
        locationId: primary,
        isPrimary: true,
      );
    });
  };
});
