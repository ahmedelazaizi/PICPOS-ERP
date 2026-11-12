// ApiDataHandler - storage-location tree, location CRUD, product↔location
// assignment and the shared location/warehouse-scope helpers (inventory plan
// P2b). Client desktops in server mode write locations through these routes.
//
//   GET  /api/warehouses/<id>/locations             warehouses_view
//   POST /api/warehouse-locations                   warehouses_manage
//   PUT  /api/warehouse-locations/<id>              warehouses_manage
//   POST /api/warehouse-locations/<id>/deactivate   warehouses_manage
//   PUT  /api/products/<id>/locations               warehouses_manage
//
// `<id>` is a numeric server id OR a global id (clients address rows by global
// id: local ids differ between machines). Validation failures are 422 with a
// stable `error`/`code`: location_cycle, location_code_duplicate,
// location_has_stock, location_warehouse_mismatch (plus location_depth,
// location_has_children, location_inactive, location_not_found,
// location_invalid_parent, location_default_immutable, location_type_invalid,
// location_code_required, ...). A user whose warehouse scope excludes the
// warehouse gets 403 `warehouse_scope`. Writes honour `X-Idempotency-Key`
// (a replay returns the first response with `replayed: true`); a create also
// dedups on its `globalId`.
part of '../api_data_handler.dart';

/// A response raised from inside a handler body so `withBroadcast` does not
/// fan out a change that never happened.
class _LocResponse implements Exception {
  _LocResponse(this.response);
  final Response response;
}

/// Substring of a domain StateError (from the location DAO) → stable code.
const _kLocationErrorCodes = <(String, String)>[
  ('دورة في الشجرة', 'location_cycle'),
  ('تجاوزت شجرة', 'location_depth'),
  ('رمز الموقع مستخدم', 'location_code_duplicate'),
  ('انقل رصيد الموقع', 'location_has_stock'),
  ('لا يتبع المستودع', 'location_warehouse_mismatch'),
  ('عطّل المواقع الفرعية', 'location_has_children'),
  ('احذف المواقع الفرعية', 'location_has_children'),
  ('الموقع غير مفعّل', 'location_inactive'),
  ('الموقع غير موجود', 'location_not_found'),
  ('لا يمكن جعل «بدون موقع»', 'location_invalid_parent'),
  ('الخانة لا تحوي', 'location_invalid_parent'),
  ('«بدون موقع» لا يُعيَّن', 'location_default_not_assignable'),
];

bool _locTruthy(Object? v) => v == 1 || v == true;

extension ApiDataLocationsRoutes on ApiDataHandler {
  // ═══════════════════════════════════════════════════════════════
  // Shared helpers (also used by transfers, bonds and warehouse edits)
  // ═══════════════════════════════════════════════════════════════

  Response _locFail(String code, String message, [int status = 422]) =>
      Response(status,
          body: json.encode({
            'success': false,
            'error': code,
            'code': code,
            'message': message,
          }),
          headers: const {'Content-Type': 'application/json'});

  /// A domain failure of the location / stock-guard layer as its HTTP
  /// response (422 with a stable code, 409 `insufficient_stock`), or null when
  /// [e] is not one of those (the caller falls back to `ApiErrors.fail`).
  Response? _locationFailure(Object e) {
    if (e is _LocResponse) return e.response;
    if (e is ArgumentError) {
      return '$e'.contains('locationType')
          ? _locFail('location_type_invalid', 'نوع الموقع غير صالح')
          : null;
    }
    if (e is! StateError) return null;
    final text = e.message;
    if (text.contains('أقل من المطلوب') || text.contains('لا يكفي للصرف')) {
      return _locFail('insufficient_stock', text, 409);
    }
    if (text.contains('غير مربوط')) {
      return _locFail('inventory_accounts_unmapped', text, 409);
    }
    for (final (needle, code) in _kLocationErrorCodes) {
      if (text.contains(needle)) return _locFail(code, text);
    }
    return null;
  }

  /// 403 `warehouse_scope` when the signed-in user is limited to warehouses
  /// that do not include [warehouseId] (null scope = unrestricted).
  Future<Response?> _warehouseScopeDenied(Request request, int warehouseId) async {
    final userId = ApiUserCtx.userIdOf(request);
    final scope = userId == null ? null : await db.getWarehouseScopeForUser(userId);
    if (scope != null && !scope.contains(warehouseId)) {
      return Response(403,
          body: json.encode({'error': 'warehouse_scope'}),
          headers: const {'Content-Type': 'application/json'});
    }
    return null;
  }

  Future<Map<String, dynamic>?> _locationRow(String column, Object value) async =>
      (await db.customSelect(
        'SELECT * FROM warehouse_locations WHERE $column = ? AND deleted_at IS NULL',
        variables: [
          value is int ? Variable<int>(value) : Variable<String>('$value'),
        ],
      ).getSingleOrNull())
          ?.data;

  /// A location addressed by a path segment: numeric id or global id.
  Future<Map<String, dynamic>?> _locationByRef(String ref) {
    final n = int.tryParse(ref);
    return n != null ? _locationRow('id', n) : _locationRow('global_id', ref);
  }

  /// The server id of the location a body names (`<idKey>` / `<gidKey>`), or
  /// null when it names none. A global id wins; a reference that resolves to
  /// no live location is `location_not_found`.
  Future<int?> _bodyLocationId(
      Map<String, dynamic> m, String idKey, String gidKey) async {
    final gid = (m[gidKey] as String?)?.trim();
    final Map<String, dynamic>? row;
    if (gid != null && gid.isNotEmpty) {
      row = await _locationRow('global_id', gid);
    } else {
      final id = parseIntNullable(m[idKey]);
      if (id == null) return null;
      row = await _locationRow('id', id);
    }
    if (row == null) throw StateError('الموقع غير موجود');
    return (row['id'] as num).toInt();
  }

  /// The server id of the warehouse a body/path names, or null.
  Future<int?> _warehouseIdFromRef({Object? id, Object? globalId}) async {
    final gid = (globalId as String?)?.trim();
    if (gid != null && gid.isNotEmpty) {
      return (await (db.select(db.warehouses)
                ..where((w) => w.globalId.equals(gid))
                ..limit(1))
              .getSingleOrNull())
          ?.id;
    }
    final n = id is int ? id : int.tryParse('$id');
    if (n == null) return null;
    return (await (db.select(db.warehouses)
              ..where((w) => w.id.equals(n))
              ..limit(1))
            .getSingleOrNull())
        ?.id;
  }

  Future<Response?> _locReplay(Request request) async {
    final key = request.headers['x-idempotency-key'];
    if (key == null || key.isEmpty) return null;
    final cached = await checkIdempotency(key);
    return cached == null ? null : jsonResponse({...cached, 'replayed': true});
  }

  Future<void> _locRemember(Request request, Map<String, dynamic> body,
      String action) async {
    final key = request.headers['x-idempotency-key'];
    if (key == null || key.isEmpty) return;
    await storeIdempotency(key, body, actionType: action);
  }

  Map<String, dynamic> _locationJson(
      Map<String, dynamic> r, Map<int, String?> gidById) {
    final parent = (r['parent_id'] as num?)?.toInt();
    return {
      'id': (r['id'] as num).toInt(),
      'globalId': r['global_id'],
      'warehouseId': (r['warehouse_id'] as num).toInt(),
      'code': r['bin_code'],
      'name': r['name'],
      'notes': r['notes'],
      'aisle': r['aisle'],
      'rack': r['rack'],
      'shelf': r['shelf'],
      'barcode': r['barcode'],
      'parentId': parent,
      'parentGlobalId': parent == null ? null : gidById[parent],
      'locationType': r['location_type'],
      'isDefault': _locTruthy(r['is_default']),
      'isActive': _locTruthy(r['is_active']),
    };
  }

  /// `Value` for an optional text field that changes only when its key is sent.
  Value<String?> _locText(Map<String, dynamic> data, String key) =>
      data.containsKey(key)
          ? Value(data[key] == null ? null : '${data[key]}')
          : const Value.absent();

  /// Trimmed text or null for empty/absent.
  String? _whText(Object? v) {
    final s = v == null ? null : '$v'.trim();
    return (s == null || s.isEmpty) ? null : s;
  }

  /// `warehouse_code_duplicate` (422) when another warehouse already uses [code].
  Future<void> _assertWarehouseCodeFree(String? code, {int? exceptId}) async {
    if (code == null) return;
    final rows = await db.customSelect(
      'SELECT id FROM warehouses WHERE UPPER(code) = UPPER(?)',
      variables: [Variable<String>(code)],
    ).get();
    if (rows.any((r) => (r.data['id'] as num).toInt() != exceptId)) {
      throw _LocResponse(
          _locFail('warehouse_code_duplicate', 'رمز المستودع مستخدم'));
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // GET /api/warehouses/<id>/locations
  // ═══════════════════════════════════════════════════════════════

  /// `?format=tree|flat` (default flat) and `?active=1` (active only).
  Future<Response> getWarehouseLocations(Request request, String id) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.warehousesView);
      if (perm != null) return perm;
      final n = int.tryParse(id);
      final warehouseId = await _warehouseIdFromRef(
          id: n, globalId: n == null ? id : null);
      if (warehouseId == null) {
        return _locFail('warehouse_not_found', 'المستودع غير موجود', 404);
      }
      final denied = await _warehouseScopeDenied(request, warehouseId);
      if (denied != null) return denied;
      final q = request.requestedUri.queryParameters;
      final activeOnly = q['active'] == '1' || q['active'] == 'true';
      final flat = await db.locationsForWarehouse(warehouseId, activeOnly: activeOnly);
      final gidById = {
        for (final r in flat) (r['id'] as num).toInt(): r['global_id'] as String?,
      };
      final wh = await (db.select(db.warehouses)
            ..where((w) => w.id.equals(warehouseId)))
          .getSingle();
      final body = <String, dynamic>{
        'success': true,
        'warehouseId': warehouseId,
        'warehouseGlobalId': wh.globalId,
        'format': q['format'] == 'tree' ? 'tree' : 'flat',
      };
      if (q['format'] == 'tree') {
        Map<String, dynamic> node(WarehouseLocationNode n) => {
              ..._locationJson(n.row, gidById),
              'depth': n.depth,
              'children': [for (final c in n.children) node(c)],
            };
        final forest = await db.locationTree(warehouseId, activeOnly: activeOnly);
        body['locations'] = [for (final root in forest) node(root)];
      } else {
        body['locations'] = [for (final r in flat) _locationJson(r, gidById)];
      }
      return jsonResponse(body);
    } catch (e) {
      return _locationFailure(e) ??
          ApiErrors.fail(e, 'Failed to list warehouse locations');
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // POST /api/warehouse-locations
  // ═══════════════════════════════════════════════════════════════

  /// Body: `warehouseId|warehouseGlobalId`, `code`, optional `name`, `notes`,
  /// `aisle`, `rack`, `shelf`, `locationType`, `parentId|parentGlobalId`,
  /// `globalId` (client-minted; a repeat returns the same row, `duplicate`).
  Future<Response> postWarehouseLocation(Request request) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.warehousesManage);
      if (perm != null) return perm;
      final replay = await _locReplay(request);
      if (replay != null) return replay;
      final data =
          json.decode(await request.readAsString()) as Map<String, dynamic>;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'postWarehouseLocation',
        tables: const {'warehouse_locations'},
        body: () async {
          final warehouseId = await _warehouseIdFromRef(
              id: data['warehouseId'], globalId: data['warehouseGlobalId']);
          if (warehouseId == null) {
            throw _LocResponse(
                _locFail('warehouse_not_found', 'المستودع غير موجود', 404));
          }
          final denied = await _warehouseScopeDenied(request, warehouseId);
          if (denied != null) throw _LocResponse(denied);
          final gid = _whText(data['globalId']);
          if (gid != null) {
            final existing = await _locationRow('global_id', gid);
            if (existing != null) {
              return jsonResponse({
                'success': true,
                'id': (existing['id'] as num).toInt(),
                'globalId': gid,
                'duplicate': true,
              });
            }
          }
          final code = _whText(data['code'] ?? data['binCode']);
          if (code == null) {
            throw _LocResponse(
                _locFail('location_code_required', 'رمز الموقع مطلوب'));
          }
          final parentId =
              await _bodyLocationId(data, 'parentId', 'parentGlobalId');
          final int id;
          try {
            id = await db.saveWarehouseLocation(
              warehouseId: warehouseId,
              binCode: code,
              aisle: data['aisle'] as String?,
              rack: data['rack'] as String?,
              shelf: data['shelf'] as String?,
              name: data['name'] as String?,
              notes: data['notes'] as String?,
              parentId: parentId,
              locationType: _whText(data['locationType']),
              globalId: gid,
            );
          } on Exception catch (e) {
            // the loser of a race on UNIQUE(warehouse_id, bin_code)
            if (isUniqueViolation(e)) {
              throw _LocResponse(_locFail(
                  'location_code_duplicate', 'رمز الموقع مستخدم في هذا المستودع.'));
            }
            rethrow;
          }
          final row = (await _locationRow('id', id))!;
          final out = {
            'success': true,
            'id': id,
            'globalId': row['global_id'],
          };
          await _locRemember(request, out, 'postWarehouseLocation');
          return jsonResponse(out);
        },
      );
    } catch (e) {
      debugPrint('[API] postWarehouseLocation error: $e');
      return _locationFailure(e) ??
          ApiErrors.fail(e, 'Failed to create warehouse location');
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // PUT /api/warehouse-locations/<id>
  // ═══════════════════════════════════════════════════════════════

  /// Partial update: only the keys sent change. `code`, `name`, `notes`,
  /// `aisle`, `rack`, `shelf`, `locationType`, `parentId|parentGlobalId`
  /// (null/empty clears the parent), `isActive` (true re-activates; false is
  /// the deactivate rule). The DEFAULT («بدون موقع») bin is immutable.
  Future<Response> putWarehouseLocation(Request request, String id) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.warehousesManage);
      if (perm != null) return perm;
      final replay = await _locReplay(request);
      if (replay != null) return replay;
      final data =
          json.decode(await request.readAsString()) as Map<String, dynamic>;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'putWarehouseLocation',
        tables: const {'warehouse_locations'},
        body: () async {
          final row = await _locationByRef(id);
          if (row == null) {
            throw _LocResponse(
                _locFail('location_not_found', 'الموقع غير موجود', 404));
          }
          final locationId = (row['id'] as num).toInt();
          final warehouseId = (row['warehouse_id'] as num).toInt();
          final denied = await _warehouseScopeDenied(request, warehouseId);
          if (denied != null) throw _LocResponse(denied);
          if (_locTruthy(row['is_default'])) {
            throw _LocResponse(_locFail('location_default_immutable',
                'لا يمكن تعديل «بدون موقع».'));
          }
          final code = data.containsKey('code') || data.containsKey('binCode')
              ? _whText(data['code'] ?? data['binCode'])
              : row['bin_code'] as String?;
          if (code == null) {
            throw _LocResponse(
                _locFail('location_code_required', 'رمز الموقع مطلوب'));
          }
          final hasParent =
              data.containsKey('parentId') || data.containsKey('parentGlobalId');
          final parentId = hasParent
              ? await _bodyLocationId(data, 'parentId', 'parentGlobalId')
              : null;
          if (data.containsKey('locationType')) {
            // an empty value clears the type
            data['locationType'] = _whText(data['locationType']);
          }
          await db.editWarehouseLocation(
            locationId: locationId,
            binCode: code,
            aisle: data.containsKey('aisle')
                ? data['aisle'] as String?
                : row['aisle'] as String?,
            rack: data.containsKey('rack')
                ? data['rack'] as String?
                : row['rack'] as String?,
            shelf: data.containsKey('shelf')
                ? data['shelf'] as String?
                : row['shelf'] as String?,
            name: _locText(data, 'name'),
            notes: _locText(data, 'notes'),
            parentId: hasParent ? Value(parentId) : const Value.absent(),
            locationType: _locText(data, 'locationType'),
          );
          if (data.containsKey('isActive')) {
            if (_locTruthy(data['isActive'])) {
              if (!_locTruthy(row['is_active'])) {
                await db.activateWarehouseLocation(locationId);
              }
            } else {
              await db.deactivateWarehouseLocation(locationId);
            }
          }
          final out = {
            'success': true,
            'id': locationId,
            'globalId': row['global_id'],
          };
          await _locRemember(request, out, 'putWarehouseLocation');
          return jsonResponse(out);
        },
      );
    } catch (e) {
      debugPrint('[API] putWarehouseLocation error: $e');
      return _locationFailure(e) ??
          ApiErrors.fail(e, 'Failed to update warehouse location');
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // POST /api/warehouse-locations/<id>/deactivate
  // ═══════════════════════════════════════════════════════════════

  /// Refused (`location_has_stock`) while the location holds stock, and while
  /// it has active sub-locations (`location_has_children`).
  Future<Response> postWarehouseLocationDeactivate(Request request, String id) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.warehousesManage);
      if (perm != null) return perm;
      final replay = await _locReplay(request);
      if (replay != null) return replay;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'postWarehouseLocationDeactivate',
        tables: const {'warehouse_locations'},
        body: () async {
          final row = await _locationByRef(id);
          if (row == null) {
            throw _LocResponse(
                _locFail('location_not_found', 'الموقع غير موجود', 404));
          }
          final locationId = (row['id'] as num).toInt();
          final denied = await _warehouseScopeDenied(
              request, (row['warehouse_id'] as num).toInt());
          if (denied != null) throw _LocResponse(denied);
          if (_locTruthy(row['is_default'])) {
            throw _LocResponse(_locFail('location_default_immutable',
                'لا يمكن تعطيل «بدون موقع».'));
          }
          await db.deactivateWarehouseLocation(locationId);
          final out = {
            'success': true,
            'id': locationId,
            'globalId': row['global_id'],
            'isActive': false,
          };
          await _locRemember(request, out, 'postWarehouseLocationDeactivate');
          return jsonResponse(out);
        },
      );
    } catch (e) {
      debugPrint('[API] postWarehouseLocationDeactivate error: $e');
      return _locationFailure(e) ??
          ApiErrors.fail(e, 'Failed to deactivate warehouse location');
    }
  }

  // ═══════════════════════════════════════════════════════════════
  // PUT /api/products/<id>/locations
  // ═══════════════════════════════════════════════════════════════

  /// Replaces the product's locations in ONE warehouse. Body:
  /// `warehouseId|warehouseGlobalId`, `locations: [{locationId|locationGlobalId,
  /// isPrimary}]` (the first primary wins, else the first entry; `[]` clears).
  Future<Response> putProductLocations(Request request, String id) async {
    try {
      final perm = await ApiUserCtx.requirePermission(
          request, db, PermissionCodes.warehousesManage);
      if (perm != null) return perm;
      final replay = await _locReplay(request);
      if (replay != null) return replay;
      final data =
          json.decode(await request.readAsString()) as Map<String, dynamic>;
      return await ApiHandlerBase.withBroadcast<Response>(
        endpointLabel: 'putProductLocations',
        tables: const {'product_locations'},
        body: () async {
          final n = int.tryParse(id);
          final productGid = _whText(data['productGlobalId']) ?? (n == null ? id : null);
          final product = await (db.select(db.products)
                ..where((p) => productGid != null
                    ? p.globalId.equals(productGid)
                    : p.id.equals(n!))
                ..limit(1))
              .getSingleOrNull();
          if (product == null) {
            throw _LocResponse(
                _locFail('product_not_found', 'الصنف غير موجود', 404));
          }
          final warehouseId = await _warehouseIdFromRef(
              id: data['warehouseId'], globalId: data['warehouseGlobalId']);
          if (warehouseId == null) {
            throw _LocResponse(
                _locFail('warehouse_not_found', 'المستودع غير موجود', 404));
          }
          final denied = await _warehouseScopeDenied(request, warehouseId);
          if (denied != null) throw _LocResponse(denied);
          final raw = data['locations'];
          if (raw is! List) {
            throw _LocResponse(
                _locFail('locations_required', 'قائمة المواقع مطلوبة'));
          }
          final wanted = <int, bool>{}; // location id → primary
          for (final item in raw) {
            final m = item as Map<String, dynamic>;
            final locId = await _bodyLocationId(m, 'locationId', 'locationGlobalId');
            if (locId == null) {
              throw _LocResponse(_locFail('location_not_found', 'الموقع غير موجود'));
            }
            wanted[locId] = _locTruthy(m['isPrimary']) || m['isPrimary'] == 'true';
          }
          await db.transaction(() async {
            final current = await db.productLocations(product.id, warehouseId: warehouseId);
            for (final c in current) {
              final locId = (c['location_id'] as num).toInt();
              if (!wanted.containsKey(locId)) {
                await db.unassignProductLocation(
                    productId: product.id, warehouseId: warehouseId, locationId: locId);
              }
            }
            final primary = wanted.entries
                .firstWhere((e) => e.value,
                    orElse: () => wanted.entries.isEmpty
                        ? const MapEntry(0, false)
                        : wanted.entries.first)
                .key;
            // non-primary first, the primary last: it demotes any other primary
            for (final locId in wanted.keys.where((k) => k != primary)) {
              await db.assignProductLocation(
                  productId: product.id,
                  warehouseId: warehouseId,
                  locationId: locId,
                  isPrimary: false);
            }
            if (wanted.isNotEmpty) {
              await db.assignProductLocation(
                  productId: product.id,
                  warehouseId: warehouseId,
                  locationId: primary,
                  isPrimary: true);
            }
          });
          final saved = await db.productLocations(product.id, warehouseId: warehouseId);
          final out = {
            'success': true,
            'productId': product.id,
            'warehouseId': warehouseId,
            'locations': [
              for (final s in saved)
                {
                  'locationId': (s['location_id'] as num).toInt(),
                  'code': s['bin_code'],
                  'isPrimary': _locTruthy(s['is_primary']),
                },
            ],
          };
          await _locRemember(request, out, 'putProductLocations');
          return jsonResponse(out);
        },
      );
    } catch (e) {
      debugPrint('[API] putProductLocations error: $e');
      return _locationFailure(e) ??
          ApiErrors.fail(e, 'Failed to assign product locations');
    }
  }
}
