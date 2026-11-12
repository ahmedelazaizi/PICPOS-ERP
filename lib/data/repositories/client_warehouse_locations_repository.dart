import 'package:uuid/uuid.dart';

import '../../domain/repositories/warehouse_locations_repository.dart';
import '../../services/client_write_interceptor.dart';
import '../database/database.dart' show Warehouse, WarehouseLocationNode;

/// The server-facing half of a client/mirror write. Kept as a small seam so a
/// test can fake it; the production one forwards to [ClientWriteInterceptor].
abstract class WarehouseLocationsRemote {
  /// Server id when accepted; null when queued offline (caller writes locally
  /// with the same global id).
  Future<int?> createLocation(LocationDraft d, String globalId);

  /// true = accepted or queued; false = not routable (caller writes locally).
  Future<bool> editLocation(int id, Map<String, dynamic> fields);
  Future<bool> deactivateLocation(int id);
  Future<int?> createWarehouse(WarehouseDraft d, String globalId);
  Future<bool> updateWarehouse(int id, Map<String, dynamic> fields);
}

class InterceptorWarehouseLocationsRemote implements WarehouseLocationsRemote {
  const InterceptorWarehouseLocationsRemote();

  @override
  Future<int?> createLocation(LocationDraft d, String globalId) =>
      ClientWriteInterceptor.saveWarehouseLocation(
        warehouseId: d.warehouseId,
        code: d.code,
        name: d.name,
        notes: d.notes,
        parentId: d.parentId,
        locationType: d.type,
        globalId: globalId,
      );

  @override
  Future<bool> editLocation(int id, Map<String, dynamic> fields) =>
      ClientWriteInterceptor.editWarehouseLocation(id, fields);

  @override
  Future<bool> deactivateLocation(int id) =>
      ClientWriteInterceptor.deactivateWarehouseLocation(id);

  @override
  Future<int?> createWarehouse(WarehouseDraft d, String globalId) =>
      ClientWriteInterceptor.createWarehouse(
        name: d.name.trim(),
        globalId: globalId,
        extra: _warehouseFields(d),
      );

  @override
  Future<bool> updateWarehouse(int id, Map<String, dynamic> fields) =>
      ClientWriteInterceptor.updateWarehouse(id, fields);
}

String? _clean(String? v) {
  final t = v?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

Map<String, dynamic> _warehouseFields(WarehouseDraft d) => {
  'type': d.type,
  'code': _clean(d.code),
  'address': _clean(d.address),
  'notes': _clean(d.notes),
  'costCenterId': d.costCenterId,
};

/// Client/mirror-mode repository: every write goes to the server first through
/// the interceptor; reads and the local fallback (server unreachable, row not
/// routable) use the local repository. Standalone/server hosts keep using the
/// local repository directly.
class ClientWarehouseLocationsRepository
    implements WarehouseLocationsRepository {
  ClientWarehouseLocationsRepository(this._local, this._remote);

  final WarehouseLocationsRepository _local;
  final WarehouseLocationsRemote _remote;

  @override
  Future<List<Warehouse>> warehouses() => _local.warehouses();

  @override
  Future<Warehouse?> warehouse(int id) => _local.warehouse(id);

  @override
  Future<List<WarehouseLocationNode>> locationTree(
    int warehouseId, {
    bool activeOnly = false,
  }) => _local.locationTree(warehouseId, activeOnly: activeOnly);

  @override
  Future<Map<int, double>> locationQuantities(int warehouseId) =>
      _local.locationQuantities(warehouseId);

  @override
  Future<WarehouseSummary> summary(int warehouseId) =>
      _local.summary(warehouseId);

  @override
  Future<int> saveLocation(LocationDraft d) async {
    final id = d.id;
    if (id == null) {
      final gid = d.globalId ?? const Uuid().v7();
      final serverId = await _remote.createLocation(d, gid);
      if (serverId != null) return serverId;
      return _local.saveLocation(
        LocationDraft(
          warehouseId: d.warehouseId,
          code: d.code,
          name: d.name,
          type: d.type,
          parentId: d.parentId,
          notes: d.notes,
          globalId: gid,
        ),
      );
    }
    final handled = await _remote.editLocation(id, {
      'code': d.code.trim(),
      'name': _clean(d.name),
      'notes': _clean(d.notes),
      'parentId': d.parentId,
      'locationType': d.type,
    });
    if (handled) return id;
    return _local.saveLocation(d);
  }

  @override
  Future<void> setLocationActive(int locationId, bool active) async {
    final handled = active
        ? await _remote.editLocation(locationId, {'isActive': true})
        : await _remote.deactivateLocation(locationId);
    if (!handled) await _local.setLocationActive(locationId, active);
  }

  @override
  Future<int> saveWarehouse(WarehouseDraft d) async {
    if (d.name.trim().isEmpty) throw ArgumentError.value(d.name, 'name');
    final id = d.id;
    if (id == null) {
      final gid = d.globalId ?? const Uuid().v7();
      final serverId = await _remote.createWarehouse(d, gid);
      if (serverId != null) return serverId;
      return _local.saveWarehouse(
        WarehouseDraft(
          name: d.name,
          code: d.code,
          type: d.type,
          address: d.address,
          notes: d.notes,
          costCenterId: d.costCenterId,
          globalId: gid,
        ),
      );
    }
    final handled = await _remote.updateWarehouse(id, {
      'name': d.name.trim(),
      ..._warehouseFields(d),
    });
    if (handled) return id;
    return _local.saveWarehouse(d);
  }

  @override
  Future<void> setWarehouseActive(int warehouseId, bool active) async {
    final w = await _local.warehouse(warehouseId);
    if (w == null) return;
    if (!active && (w.isDefault || w.isSystemDefault)) {
      throw StateError('لا يمكن تعطيل المستودع الافتراضي.');
    }
    final handled = await _remote.updateWarehouse(warehouseId, {
      'isActive': active,
    });
    if (!handled) await _local.setWarehouseActive(warehouseId, active);
  }
}
