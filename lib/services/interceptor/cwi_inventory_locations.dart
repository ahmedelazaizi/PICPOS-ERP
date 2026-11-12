part of '../client_write_interceptor.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Inventory locations (v200) — client desktops write THROUGH the server.
//
// Location CRUD, product↔location assignment, and the global-id enrichment the
// stock-transfer / inventory-bond payloads need. Local ids differ between a
// client and the server, so every reference travels as a GLOBAL id
// (`…GlobalId`); the server resolves by it first.
//
// Part of the ClientWriteInterceptor library.
// ═══════════════════════════════════════════════════════════════════════════

class _CwiInventoryLocations {
  _CwiInventoryLocations._();

  static Future<String?> _globalIdOf(String table, int id) async {
    final db = ClientWriteInterceptor._db;
    if (db == null) return null;
    try {
      final row = await db.customSelect(
        'SELECT global_id FROM $table WHERE id = ?',
        variables: [Variable<int>(id)],
      ).getSingleOrNull();
      final gid = row?.data['global_id'] as String?;
      return (gid == null || gid.isEmpty) ? null : gid;
    } catch (e) {
      debugPrint('[ClientInterceptor] global id lookup ($table #$id) failed: $e');
      return null;
    }
  }

  /// `fooId` → `fooGlobalId` for one id key of [m] (no-op without a local id
  /// or a global id).
  static Future<void> _ref(Map<String, dynamic> m, String key, String table) async {
    final id = m[key];
    if (id is! int) return;
    final gid = await _globalIdOf(table, id);
    if (gid != null) m[key.replaceFirst(RegExp(r'Id$'), 'GlobalId')] = gid;
  }

  /// Adds the global ids of every warehouse / location reference a bond or
  /// transfer [payload] carries (header and per line). Idempotent.
  static Future<void> enrichRefs(Map<String, dynamic> payload) async {
    for (final k in const ['warehouseId', 'fromWarehouseId', 'toWarehouseId']) {
      await _ref(payload, k, 'warehouses');
    }
    for (final k in const ['locationId', 'fromLocationId', 'toLocationId', 'parentId']) {
      await _ref(payload, k, 'warehouse_locations');
    }
    for (final item in (payload['items'] as List? ?? const [])) {
      if (item is Map<String, dynamic>) {
        await _ref(item, 'locationId', 'warehouse_locations');
      }
    }
  }

  /// The wire fields a transfer needs beyond its stock lines.
  static Future<Map<String, dynamic>> transferRefs({
    required int fromWarehouseId,
    required int toWarehouseId,
    int? fromLocationId,
    int? toLocationId,
  }) async {
    final refs = <String, dynamic>{
      'fromWarehouseId': fromWarehouseId,
      'toWarehouseId': toWarehouseId,
      'fromLocationId': fromLocationId,
      'toLocationId': toLocationId,
    }..removeWhere((_, v) => v == null);
    await enrichRefs(refs);
    return refs;
  }

  // ── Location CRUD ─────────────────────────────────────────────────────────

  /// Creates a location on the server; returns its server id (null when
  /// queued offline — the caller then writes locally with the same
  /// [globalId], exactly like `createWarehouse`).
  static Future<int?> saveLocation({
    required int warehouseId,
    required String code,
    String? aisle,
    String? rack,
    String? shelf,
    String? name,
    String? notes,
    int? parentId,
    String? locationType,
    String? globalId,
  }) async {
    if (!SyncInterceptor.isClientMode) return null;
    debugPrint('[ClientInterceptor] Routing location create to server');
    final payload = <String, dynamic>{
      'warehouseId': warehouseId,
      'code': code,
      'aisle': aisle,
      'rack': rack,
      'shelf': shelf,
      'name': name,
      'notes': notes,
      'parentId': parentId,
      'locationType': locationType,
      'globalId': (globalId != null && globalId.isNotEmpty)
          ? globalId
          : const Uuid().v7(),
    };
    await enrichRefs(payload);
    return ClientWriteInterceptor._tryOrQueue<int>(
      tableName: 'warehouse_locations',
      operation: 'insert',
      payload: payload,
      serverCall: (key) => ClientWriteInterceptor._proxy
          .createWarehouseLocation(payload, idempotencyKey: key),
    );
  }

  /// Edits a location by its LOCAL id; [fields] uses the API names (`code`,
  /// `name`, `notes`, `aisle`, `rack`, `shelf`, `parentId`, `locationType`,
  /// `isActive`). A `parentId` key is shipped as `parentGlobalId` too.
  static Future<bool> editLocation(int id, Map<String, dynamic> fields) async {
    if (!SyncInterceptor.isClientMode) return false;
    final gid = await _globalIdOf('warehouse_locations', id);
    if (gid == null) return false; // unknown here: let the local path run
    debugPrint('[ClientInterceptor] Routing location edit to server');
    final payload = <String, dynamic>{...fields, 'globalId': gid};
    await _ref(payload, 'parentId', 'warehouse_locations');
    return ClientWriteInterceptor._tryOrQueueVoid(
      tableName: 'warehouse_locations',
      operation: 'update',
      payload: payload,
      serverCall: (key) => ClientWriteInterceptor._proxy
          .updateWarehouseLocation(gid, payload, idempotencyKey: key),
    );
  }

  static Future<bool> deactivateLocation(int id) async {
    if (!SyncInterceptor.isClientMode) return false;
    final gid = await _globalIdOf('warehouse_locations', id);
    if (gid == null) return false;
    debugPrint('[ClientInterceptor] Routing location deactivate to server');
    return ClientWriteInterceptor._tryOrQueueVoid(
      tableName: 'warehouse_locations',
      operation: 'deactivate',
      payload: {'globalId': gid},
      serverCall: (key) => ClientWriteInterceptor._proxy
          .deactivateWarehouseLocation(gid, idempotencyKey: key),
    );
  }

  /// Replaces a product's locations in one warehouse. [locations] items are
  /// `{locationId, isPrimary}` (local ids); the first primary wins, an empty
  /// list clears the assignment.
  static Future<bool> assignProductLocations({
    required int productId,
    required int warehouseId,
    required List<Map<String, dynamic>> locations,
  }) async {
    if (!SyncInterceptor.isClientMode) return false;
    debugPrint('[ClientInterceptor] Routing product locations to server');
    final payload = <String, dynamic>{
      'productId': productId,
      'productGlobalId': await _CwiCoreSupport.lookupProductGlobalId(productId),
      'warehouseId': warehouseId,
      'locations': [for (final l in locations) {...l}],
    };
    await enrichRefs(payload);
    for (final l in payload['locations'] as List) {
      await _ref(l as Map<String, dynamic>, 'locationId', 'warehouse_locations');
    }
    return ClientWriteInterceptor._tryOrQueueVoid(
      tableName: 'product_locations',
      operation: 'replace',
      payload: payload,
      serverCall: (key) => ClientWriteInterceptor._proxy.assignProductLocations(
        (payload['productGlobalId'] as String?) ?? '$productId',
        payload,
        idempotencyKey: key,
      ),
    );
  }
}
