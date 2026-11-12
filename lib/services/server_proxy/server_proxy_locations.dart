// ServerProxy - storage locations (v200) and product↔location assignment.
part of '../server_proxy.dart';

/// Client → server writes for `warehouse_locations` / `product_locations`.
/// The location / product is addressed by its GLOBAL id in the path (the server
/// also accepts a numeric id).
extension ServerProxyLocationWrites on ServerProxy {
  /// `POST /api/warehouse-locations` → the server id of the location.
  Future<int?> createWarehouseLocation(
    Map<String, dynamic> data, {
    String? idempotencyKey,
  }) async {
    final result =
        await post('/api/warehouse-locations', data, idempotencyKey: idempotencyKey);
    return result['id'] as int?;
  }

  Future<void> updateWarehouseLocation(
    String locationRef,
    Map<String, dynamic> fields, {
    String? idempotencyKey,
  }) async {
    await put('/api/warehouse-locations/$locationRef', fields,
        idempotencyKey: idempotencyKey);
  }

  Future<void> deactivateWarehouseLocation(
    String locationRef, {
    String? idempotencyKey,
  }) async {
    await post('/api/warehouse-locations/$locationRef/deactivate', const {},
        idempotencyKey: idempotencyKey);
  }

  /// `PUT /api/products/<id>/locations`: replaces the product's locations in
  /// one warehouse (`warehouseId|warehouseGlobalId`, `locations: [{locationId|
  /// locationGlobalId, isPrimary}]`).
  Future<void> assignProductLocations(
    String productRef,
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) async {
    await put('/api/products/$productRef/locations', body,
        idempotencyKey: idempotencyKey);
  }
}
