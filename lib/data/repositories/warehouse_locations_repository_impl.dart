import 'package:drift/drift.dart';

import '../../domain/repositories/warehouse_locations_repository.dart';
import '../database/database.dart';

/// تنفيذُ الوضع المستقلّ: يستدعي الـDAO المحلّيّ مباشرةً.
class DaoWarehouseLocationsRepository implements WarehouseLocationsRepository {
  DaoWarehouseLocationsRepository(this._db);

  final AppDatabase _db;

  String? _clean(String? v) {
    final t = v?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  @override
  Future<List<Warehouse>> warehouses() =>
      (_db.select(_db.warehouses)
            ..where((w) => w.deletedAt.isNull())
            ..orderBy([(w) => OrderingTerm.asc(w.name)]))
          .get();

  @override
  Future<Warehouse?> warehouse(int id) => _db.getWarehouseById(id);

  @override
  Future<List<WarehouseLocationNode>> locationTree(
    int warehouseId, {
    bool activeOnly = false,
  }) => _db.locationTree(warehouseId, activeOnly: activeOnly);

  @override
  Future<Map<int, double>> locationQuantities(int warehouseId) async {
    final rows = await _db
        .customSelect(
          'SELECT location_id, COALESCE(SUM(quantity), 0) AS q FROM location_stock '
          'WHERE warehouse_id = ? GROUP BY location_id',
          variables: [Variable<int>(warehouseId)],
        )
        .get();
    return {
      for (final r in rows)
        (r.data['location_id'] as num).toInt(): (r.data['q'] as num).toDouble(),
    };
  }

  @override
  Future<WarehouseSummary> summary(int warehouseId) async {
    final bal = await _db
        .customSelect(
          'SELECT COUNT(*) AS n, COALESCE(SUM(quantity * average_cost), 0) AS v '
          'FROM inventory_balances WHERE warehouse_id = ? AND quantity > 0',
          variables: [Variable<int>(warehouseId)],
        )
        .getSingle();
    final locs = await _db.locationsForWarehouse(warehouseId, activeOnly: true);
    final real = [
      for (final l in locs)
        if (l['is_default'] != 1) l,
    ];
    final qty = await locationQuantities(warehouseId);
    final empty = real
        .where((l) => (qty[(l['id'] as num).toInt()] ?? 0).abs() < 0.000001)
        .length;
    return WarehouseSummary(
      itemCount: (bal.data['n'] as num).toInt(),
      stockValue: (bal.data['v'] as num).toDouble(),
      locationCount: real.length,
      emptyLocationCount: empty,
    );
  }

  @override
  Future<int> saveLocation(LocationDraft d) async {
    final id = d.id;
    if (id == null) {
      return _db.saveWarehouseLocation(
        warehouseId: d.warehouseId,
        binCode: d.code,
        name: _clean(d.name),
        notes: _clean(d.notes),
        parentId: d.parentId,
        locationType: d.type,
        globalId: d.globalId,
      );
    }
    await _db.editWarehouseLocation(
      locationId: id,
      binCode: d.code,
      name: Value(_clean(d.name)),
      notes: Value(_clean(d.notes)),
      parentId: Value(d.parentId),
      locationType: Value(d.type),
    );
    return id;
  }

  @override
  Future<void> setLocationActive(int locationId, bool active) => active
      ? _db.activateWarehouseLocation(locationId)
      : _db.deactivateWarehouseLocation(locationId);

  @override
  Future<int> saveWarehouse(WarehouseDraft d) async {
    final name = d.name.trim();
    if (name.isEmpty) throw ArgumentError.value(d.name, 'name');
    final id = d.id;
    if (id == null) {
      return _db.insertWarehouse(
        WarehousesCompanion.insert(
          name: name,
          type: Value(d.type),
          code: Value(_clean(d.code)),
          address: Value(_clean(d.address)),
          notes: Value(_clean(d.notes)),
          costCenterId: Value(d.costCenterId),
          globalId: Value(d.globalId),
        ),
      );
    }
    await (_db.update(_db.warehouses)..where((w) => w.id.equals(id))).write(
      WarehousesCompanion(
        name: Value(name),
        type: Value(d.type),
        code: Value(_clean(d.code)),
        address: Value(_clean(d.address)),
        notes: Value(_clean(d.notes)),
        costCenterId: Value(d.costCenterId),
      ),
    );
    return id;
  }

  @override
  Future<void> setWarehouseActive(int warehouseId, bool active) async {
    final w = await _db.getWarehouseById(warehouseId);
    if (w == null) return;
    if (!active && (w.isDefault || w.isSystemDefault)) {
      throw StateError('لا يمكن تعطيل المستودع الافتراضي.');
    }
    await (_db.update(_db.warehouses)..where((x) => x.id.equals(warehouseId)))
        .write(WarehousesCompanion(isActive: Value(active)));
  }
}
