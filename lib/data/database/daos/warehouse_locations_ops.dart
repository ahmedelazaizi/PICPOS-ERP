part of '../database.dart';

/// Storage-location kinds (owner decision Q12: zone ← aisle ← rack ← bin).
/// `area` is a free-form grouping. A NULL type (the DEFAULT bin and rows made
/// before v200) reads as `bin`.
const kWarehouseLocationTypes = <String>{'zone', 'aisle', 'rack', 'bin', 'area'};

/// Deepest allowed nesting of a location tree (root = depth 1).
const kMaxWarehouseLocationDepth = 6;

/// One node of the forest returned by `locationTree`.
class WarehouseLocationNode {
  WarehouseLocationNode(this.row, this.depth);

  /// The raw `warehouse_locations` row.
  final Map<String, dynamic> row;

  /// 1 for a root.
  final int depth;
  final List<WarehouseLocationNode> children = [];

  int get id => (row['id'] as num).toInt();
  String get code => row['bin_code'] as String;
  bool get isDefault => row['is_default'] == 1;
}

extension WarehouseLocationsOps on AppDatabase {
  Future<List<Map<String, dynamic>>> warehouseLocations(int warehouseId) =>
      locationsForWarehouse(warehouseId);

  /// Live (not deleted) locations of one warehouse, DEFAULT first.
  Future<List<Map<String, dynamic>>> locationsForWarehouse(
    int warehouseId, {
    bool activeOnly = false,
  }) async {
    final rows = await customSelect(
      'SELECT * FROM warehouse_locations WHERE warehouse_id = ? '
      'AND deleted_at IS NULL ${activeOnly ? 'AND is_active = 1 ' : ''}'
      'ORDER BY is_default DESC, bin_code',
      variables: [Variable<int>(warehouseId)],
    ).get();
    return [for (final row in rows) row.data];
  }

  /// The warehouse's locations as a forest. A node whose parent is hidden
  /// (inactive with [activeOnly]) is promoted to a root.
  Future<List<WarehouseLocationNode>> locationTree(
    int warehouseId, {
    bool activeOnly = false,
  }) async {
    final rows = await locationsForWarehouse(warehouseId, activeOnly: activeOnly);
    final ids = {for (final r in rows) (r['id'] as num).toInt()};
    final byParent = <int?, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final parent = (row['parent_id'] as num?)?.toInt();
      byParent.putIfAbsent(parent != null && ids.contains(parent) ? parent : null,
          () => []).add(row);
    }
    final seen = <int>{};
    List<WarehouseLocationNode> build(int? parent, int depth) {
      final out = <WarehouseLocationNode>[];
      for (final row in byParent[parent] ?? const <Map<String, dynamic>>[]) {
        final id = (row['id'] as num).toInt();
        if (!seen.add(id)) continue; // a corrupt cycle never loops forever
        final node = WarehouseLocationNode(row, depth);
        node.children.addAll(build(id, depth + 1));
        out.add(node);
      }
      return out;
    }

    return build(null, 1);
  }

  /// Finds a live location by its code (trimmed, case-insensitive) inside one
  /// warehouse; null when there is none.
  Future<Map<String, dynamic>?> resolveLocationByCode(
    int warehouseId,
    String code,
  ) async {
    final row = await customSelect(
      'SELECT * FROM warehouse_locations WHERE warehouse_id = ? '
      'AND deleted_at IS NULL AND UPPER(bin_code) = UPPER(?) LIMIT 1',
      variables: [Variable<int>(warehouseId), Variable<String>(code.trim())],
    ).getSingleOrNull();
    return row?.data;
  }

  /// Throws unless [locationId] is a live location of [warehouseId] (and
  /// active, unless [requireActive] is false). A null id is "no location" and
  /// returns null. Returns the location row otherwise.
  Future<Map<String, dynamic>?> assertLocationInWarehouse(
    int? locationId,
    int warehouseId, {
    bool requireActive = true,
  }) async {
    if (locationId == null) return null;
    final row = await customSelect(
      'SELECT * FROM warehouse_locations WHERE id = ? AND deleted_at IS NULL',
      variables: [Variable<int>(locationId)],
    ).getSingleOrNull();
    if (row == null || row.data['warehouse_id'] != warehouseId) {
      throw StateError('الموقع لا يتبع المستودع المحدد');
    }
    if (requireActive && row.data['is_active'] != 1) {
      throw StateError('الموقع غير مفعّل');
    }
    return row.data;
  }

  Future<int> saveWarehouseLocation({
    required int warehouseId,
    required String binCode,
    String? aisle,
    String? rack,
    String? shelf,
    String? name,
    String? notes,
    int? parentId,
    String? locationType,
    String? globalId, // a client-minted id keeps client and server rows one
  }) async {
    final code = binCode.trim();
    if (code.isEmpty) throw ArgumentError.value(binCode, 'binCode');
    return transaction(() async {
      await _assertLocationCodeFree(warehouseId, code);
      _assertLocationType(locationType);
      await _assertLocationParent(warehouseId, parentId);
      return _dmInsert('warehouse_locations', {
        'warehouse_id': warehouseId,
        'bin_code': code,
        'aisle': aisle?.trim(),
        'rack': rack?.trim(),
        'shelf': shelf?.trim(),
        'name': name?.trim(),
        'notes': notes?.trim(),
        'parent_id': parentId,
        'location_type': locationType,
        'global_id': globalId,
        'barcode': 'BIN-${UuidV7.generate()}',
      });
    });
  }

  /// Edits a non-DEFAULT location. `name`, `notes`, `parentId` and
  /// `locationType` change only when passed (`Value(null)` clears them).
  Future<void> editWarehouseLocation({
    required int locationId,
    required String binCode,
    String? aisle,
    String? rack,
    String? shelf,
    Value<String?> name = const Value.absent(),
    Value<String?> notes = const Value.absent(),
    Value<int?> parentId = const Value.absent(),
    Value<String?> locationType = const Value.absent(),
  }) async {
    final code = binCode.trim();
    if (code.isEmpty) throw ArgumentError.value(binCode, 'binCode');
    await transaction(() async {
      final row = await customSelect(
        'SELECT warehouse_id, is_default FROM warehouse_locations '
        'WHERE id = ? AND deleted_at IS NULL',
        variables: [Variable<int>(locationId)],
      ).getSingleOrNull();
      if (row == null || row.data['is_default'] == 1) return;
      final warehouseId = (row.data['warehouse_id'] as num).toInt();
      await _assertLocationCodeFree(warehouseId, code, exceptId: locationId);
      if (locationType.present) _assertLocationType(locationType.value);
      if (parentId.present) {
        await _assertLocationParent(warehouseId, parentId.value,
            selfId: locationId,
            selfType: locationType.present ? locationType.value : null);
      }
      final sets = <String>[
        'bin_code = ?', 'aisle = ?', 'rack = ?', 'shelf = ?',
      ];
      final vars = <Variable<Object>>[
        Variable<String>(code), Variable<String>(aisle?.trim()),
        Variable<String>(rack?.trim()), Variable<String>(shelf?.trim()),
      ];
      void optional(String column, Value<String?> value) {
        if (!value.present) return;
        sets.add('$column = ?');
        vars.add(Variable<String>(value.value?.trim()));
      }

      optional('name', name);
      optional('notes', notes);
      optional('location_type', locationType);
      if (parentId.present) {
        sets.add('parent_id = ?');
        vars.add(Variable<int>(parentId.value));
      }
      await customUpdate(
        'UPDATE warehouse_locations SET ${sets.join(', ')}, '
        'last_modified_at = ?, row_version = row_version + 1 WHERE id = ?',
        variables: [...vars, Variable<int>(_dmNow()), Variable<int>(locationId)],
      );
    });
  }

  Future<List<Map<String, dynamic>>> warehouseLocationStock(int warehouseId) async {
    final rows = await customSelect(
      'SELECT s.*, p.name AS product_name, b.batch_number FROM location_stock s '
      'JOIN products p ON p.id = s.product_id '
      'LEFT JOIN product_batches b ON b.id = s.batch_id '
      'WHERE s.warehouse_id = ? AND ABS(s.quantity) > 0.000001 '
      'ORDER BY s.location_id, p.name, b.batch_number',
      variables: [Variable<int>(warehouseId)],
    ).get();
    return [for (final row in rows) row.data];
  }

  Future<bool> _locationHasStock(int locationId) async =>
      await customSelect(
        'SELECT 1 FROM location_stock WHERE location_id = ? '
        'AND (ABS(quantity) > 0.000001 OR reserved_quantity > 0) LIMIT 1',
        variables: [Variable<int>(locationId)],
      ).getSingleOrNull() != null;

  Future<bool> _locationHasChildren(int locationId, {bool activeOnly = false}) async =>
      await customSelect(
        'SELECT 1 FROM warehouse_locations WHERE parent_id = ? '
        'AND deleted_at IS NULL ${activeOnly ? 'AND is_active = 1 ' : ''}LIMIT 1',
        variables: [Variable<int>(locationId)],
      ).getSingleOrNull() != null;

  /// Refused while the location holds stock or has active sub-locations.
  Future<void> deactivateWarehouseLocation(int locationId) async {
    await transaction(() async {
      if (await _locationHasStock(locationId)) {
        throw StateError('انقل رصيد الموقع قبل تعطيله.');
      }
      if (await _locationHasChildren(locationId, activeOnly: true)) {
        throw StateError('عطّل المواقع الفرعية أولاً.');
      }
      await customUpdate(
        'UPDATE warehouse_locations SET is_active = 0, '
        'last_modified_at = ?, row_version = row_version + 1 '
        'WHERE id = ? AND is_default = 0',
        variables: [Variable<int>(_dmNow()), Variable<int>(locationId)],
      );
    });
  }

  /// Re-activates a location; its parent (if any) must be active.
  Future<void> activateWarehouseLocation(int locationId) async {
    await transaction(() async {
      final parent = await customSelect(
        'SELECT p.is_active FROM warehouse_locations l '
        'JOIN warehouse_locations p ON p.id = l.parent_id '
        'WHERE l.id = ? AND p.deleted_at IS NULL',
        variables: [Variable<int>(locationId)],
      ).getSingleOrNull();
      if (parent != null && parent.data['is_active'] != 1) {
        throw StateError('فعّل الموقع الأب أولاً.');
      }
      await customUpdate(
        'UPDATE warehouse_locations SET is_active = 1, '
        'last_modified_at = ?, row_version = row_version + 1 WHERE id = ?',
        variables: [Variable<int>(_dmNow()), Variable<int>(locationId)],
      );
    });
  }

  /// Soft-deletes a location (history keeps pointing at the row). Refused for
  /// the DEFAULT bin, and while the location holds stock, has sub-locations or
  /// is still assigned to products. The code is freed for reuse.
  Future<void> deleteWarehouseLocation(int locationId) async {
    await transaction(() async {
      final row = await customSelect(
        'SELECT bin_code, is_default FROM warehouse_locations '
        'WHERE id = ? AND deleted_at IS NULL',
        variables: [Variable<int>(locationId)],
      ).getSingleOrNull();
      if (row == null) return;
      if (row.data['is_default'] == 1) {
        throw StateError('لا يمكن حذف «بدون موقع».');
      }
      if (await _locationHasStock(locationId)) {
        throw StateError('انقل رصيد الموقع قبل حذفه.');
      }
      if (await _locationHasChildren(locationId)) {
        throw StateError('احذف المواقع الفرعية أولاً.');
      }
      final assigned = await customSelect(
        'SELECT 1 FROM product_locations WHERE location_id = ? '
        'AND deleted_at IS NULL LIMIT 1',
        variables: [Variable<int>(locationId)],
      ).getSingleOrNull();
      if (assigned != null) {
        throw StateError('ألغِ تعيين الأصناف لهذا الموقع قبل حذفه.');
      }
      final now = _dmNow();
      await customUpdate(
        'UPDATE warehouse_locations SET is_active = 0, deleted_at = ?, '
        'bin_code = ?, last_modified_at = ?, row_version = row_version + 1 '
        'WHERE id = ?',
        variables: [Variable<int>(now),
          Variable<String>('${row.data['bin_code']}~del$locationId'),
          Variable<int>(now), Variable<int>(locationId)],
      );
    });
  }

  // ── tree / code validation ────────────────────────────────────────────────

  Future<void> _assertLocationCodeFree(int warehouseId, String code,
      {int? exceptId}) async {
    final clash = await customSelect(
      'SELECT id FROM warehouse_locations WHERE warehouse_id = ? '
      'AND deleted_at IS NULL AND UPPER(bin_code) = UPPER(?)',
      variables: [Variable<int>(warehouseId), Variable<String>(code)],
    ).get();
    if (clash.any((r) => (r.data['id'] as num).toInt() != exceptId)) {
      throw StateError('رمز الموقع مستخدم في هذا المستودع.');
    }
  }

  void _assertLocationType(String? type) {
    if (type != null && !kWarehouseLocationTypes.contains(type)) {
      throw ArgumentError.value(type, 'locationType');
    }
  }

  Future<Map<String, dynamic>?> _liveLocation(int id) async => (await customSelect(
        'SELECT * FROM warehouse_locations WHERE id = ? AND deleted_at IS NULL',
        variables: [Variable<int>(id)],
      ).getSingleOrNull())
          ?.data;

  /// Height of the subtree under [id] (a leaf is 1).
  Future<int> _locationSubtreeHeight(int id, [Set<int>? seen]) async {
    final visited = seen ?? <int>{};
    if (!visited.add(id)) return 0;
    final kids = await customSelect(
      'SELECT id FROM warehouse_locations WHERE parent_id = ? AND deleted_at IS NULL',
      variables: [Variable<int>(id)],
    ).get();
    var tallest = 0;
    for (final kid in kids) {
      final h = await _locationSubtreeHeight((kid.data['id'] as num).toInt(), visited);
      if (h > tallest) tallest = h;
    }
    return tallest + 1;
  }

  /// Validates [parentId] as the parent of a (new or existing [selfId])
  /// location: same warehouse, live, not DEFAULT, not a bin, no cycle, and the
  /// resulting tree not deeper than [kMaxWarehouseLocationDepth].
  Future<void> _assertLocationParent(int warehouseId, int? parentId,
      {int? selfId, String? selfType}) async {
    if (parentId == null) return;
    var current = await _liveLocation(parentId);
    if (current == null || current['warehouse_id'] != warehouseId) {
      throw StateError('الموقع الأب لا يتبع المستودع المحدد');
    }
    if (current['is_default'] == 1) {
      throw StateError('لا يمكن جعل «بدون موقع» موقعاً أباً.');
    }
    if (current['location_type'] == 'bin') {
      throw StateError('الخانة لا تحوي مواقع فرعية.');
    }
    var depthOfParent = 0;
    final seen = <int>{};
    while (current != null) {
      final id = (current['id'] as num).toInt();
      if (id == selfId || !seen.add(id)) {
        throw StateError('لا يمكن نقل الموقع تحت أحد فروعه (دورة في الشجرة).');
      }
      depthOfParent++;
      final next = (current['parent_id'] as num?)?.toInt();
      current = next == null ? null : await _liveLocation(next);
    }
    final ownHeight = selfId == null ? 1 : await _locationSubtreeHeight(selfId);
    if (depthOfParent + ownHeight > kMaxWarehouseLocationDepth) {
      throw StateError('تجاوزت شجرة المواقع الحد الأقصى للعمق ($kMaxWarehouseLocationDepth).');
    }
  }

  // ── product ↔ location assignment ─────────────────────────────────────────

  /// Assigns [locationId] to a product in a warehouse (idempotent; revives a
  /// previously removed assignment). A product may have several locations in
  /// one warehouse; at most one is primary. The first one is always primary.
  Future<int> assignProductLocation({
    required int productId,
    required int warehouseId,
    required int locationId,
    bool isPrimary = true,
  }) async {
    return transaction(() async {
      final location = await assertLocationInWarehouse(locationId, warehouseId);
      if (location!['is_default'] == 1) {
        throw StateError('«بدون موقع» لا يُعيَّن للصنف.');
      }
      final hasPrimary = await customSelect(
        'SELECT 1 FROM product_locations WHERE product_id = ? AND warehouse_id = ? '
        'AND location_id <> ? AND deleted_at IS NULL AND is_primary = 1 LIMIT 1',
        variables: [Variable<int>(productId), Variable<int>(warehouseId),
          Variable<int>(locationId)],
      ).getSingleOrNull() != null;
      final primary = isPrimary || !hasPrimary;
      final now = _dmNow();
      if (primary && hasPrimary) {
        await customUpdate(
          'UPDATE product_locations SET is_primary = 0, last_modified_at = ?, '
          'row_version = row_version + 1 WHERE product_id = ? AND warehouse_id = ? '
          'AND location_id <> ? AND deleted_at IS NULL AND is_primary = 1',
          variables: [Variable<int>(now), Variable<int>(productId),
            Variable<int>(warehouseId), Variable<int>(locationId)],
        );
      }
      final existing = await customSelect(
        'SELECT id FROM product_locations WHERE product_id = ? '
        'AND warehouse_id = ? AND location_id = ?',
        variables: [Variable<int>(productId), Variable<int>(warehouseId),
          Variable<int>(locationId)],
      ).getSingleOrNull();
      if (existing != null) {
        final id = (existing.data['id'] as num).toInt();
        await customUpdate(
          'UPDATE product_locations SET is_primary = ?, deleted_at = NULL, '
          'last_modified_at = ?, row_version = row_version + 1 WHERE id = ?',
          variables: [Variable<int>(primary ? 1 : 0), Variable<int>(now),
            Variable<int>(id)],
        );
        return id;
      }
      return _dmInsert('product_locations', {
        'product_id': productId,
        'warehouse_id': warehouseId,
        'location_id': locationId,
        'is_primary': primary ? 1 : 0,
      });
    });
  }

  /// Removes an assignment; if it was the primary one, the oldest remaining
  /// assignment of that product in the warehouse becomes primary.
  Future<void> unassignProductLocation({
    required int productId,
    required int warehouseId,
    required int locationId,
  }) async {
    await transaction(() async {
      final row = await customSelect(
        'SELECT id, is_primary FROM product_locations WHERE product_id = ? '
        'AND warehouse_id = ? AND location_id = ? AND deleted_at IS NULL',
        variables: [Variable<int>(productId), Variable<int>(warehouseId),
          Variable<int>(locationId)],
      ).getSingleOrNull();
      if (row == null) return;
      final now = _dmNow();
      await customUpdate(
        'UPDATE product_locations SET deleted_at = ?, is_primary = 0, '
        'last_modified_at = ?, row_version = row_version + 1 WHERE id = ?',
        variables: [Variable<int>(now), Variable<int>(now),
          Variable<int>((row.data['id'] as num).toInt())],
      );
      if (row.data['is_primary'] != 1) return;
      final next = await customSelect(
        'SELECT id FROM product_locations WHERE product_id = ? AND warehouse_id = ? '
        'AND deleted_at IS NULL ORDER BY id LIMIT 1',
        variables: [Variable<int>(productId), Variable<int>(warehouseId)],
      ).getSingleOrNull();
      if (next == null) return;
      await customUpdate(
        'UPDATE product_locations SET is_primary = 1, last_modified_at = ?, '
        'row_version = row_version + 1 WHERE id = ?',
        variables: [Variable<int>(now),
          Variable<int>((next.data['id'] as num).toInt())],
      );
    });
  }

  /// product id → its primary location in [warehouseId]
  /// (`product_id`, `location_id`, `bin_code`, `name`, `barcode`).
  Future<Map<int, Map<String, dynamic>>> primaryLocations(int warehouseId) async {
    final rows = await customSelect(
      'SELECT pl.product_id, pl.location_id, l.bin_code, l.name, l.barcode '
      'FROM product_locations pl JOIN warehouse_locations l ON l.id = pl.location_id '
      'WHERE pl.warehouse_id = ? AND pl.is_primary = 1 AND pl.deleted_at IS NULL '
      'AND l.deleted_at IS NULL ORDER BY pl.id',
      variables: [Variable<int>(warehouseId)],
    ).get();
    return {
      for (final row in rows) (row.data['product_id'] as num).toInt(): row.data,
    };
  }

  /// Every live assignment of a product (optionally one warehouse), primary
  /// first: the `product_locations` columns plus `bin_code`, `location_name`,
  /// `location_active` and `warehouse_name`.
  Future<List<Map<String, dynamic>>> productLocations(
    int productId, {
    int? warehouseId,
  }) async {
    final rows = await customSelect(
      'SELECT pl.*, l.bin_code, l.name AS location_name, '
      'l.is_active AS location_active, w.name AS warehouse_name '
      'FROM product_locations pl '
      'JOIN warehouse_locations l ON l.id = pl.location_id '
      'JOIN warehouses w ON w.id = pl.warehouse_id '
      'WHERE pl.product_id = ? AND pl.deleted_at IS NULL AND l.deleted_at IS NULL '
      '${warehouseId == null ? '' : 'AND pl.warehouse_id = ? '}'
      'ORDER BY pl.warehouse_id, pl.is_primary DESC, l.bin_code',
      variables: [Variable<int>(productId),
        if (warehouseId != null) Variable<int>(warehouseId)],
    ).get();
    return [for (final row in rows) row.data];
  }

  // ── location-aware stock (used by transfers and vouchers) ─────────────────

  Future<bool> warehouseBinsEnabled() async =>
      await getSettingValue('warehouse_bins_enabled') == 'true';

  Future<double> locationStockQuantity(
      int productId, int warehouseId, int locationId) async {
    final row = await customSelect(
      'SELECT COALESCE(SUM(quantity), 0) AS q FROM location_stock '
      'WHERE product_id = ? AND warehouse_id = ? AND location_id = ?',
      variables: [Variable<int>(productId), Variable<int>(warehouseId),
        Variable<int>(locationId)],
    ).getSingle();
    return (row.data['q'] as num).toDouble();
  }

  /// With bins on and a location named, throws unless that location holds at
  /// least [quantity] of the product. No-op otherwise.
  Future<void> assertLocationHasStock({
    required int productId,
    required int warehouseId,
    required int? locationId,
    required double quantity,
    String? productName,
  }) async {
    if (locationId == null || !await warehouseBinsEnabled()) return;
    await syncDefaultBinStock(productId, warehouseId);
    final available = await locationStockQuantity(productId, warehouseId, locationId);
    if (available + 0.000001 < quantity) {
      throw StateError(
        'رصيد الموقع${productName == null ? '' : ' من "$productName"'} '
        '($available) أقل من المطلوب ($quantity)',
      );
    }
  }

  /// After an inbound warehouse leg: books [quantity] into [locationId] when
  /// bins are on and the location is not DEFAULT. [sourceLots] (the lots a
  /// transfer carried) are placed lot-for-lot; the rest goes to the lot-less
  /// row. The DEFAULT bin then re-derives as warehouse − other bins.
  Future<void> placeStockInLocation({
    required int productId,
    required int warehouseId,
    required int? locationId,
    required double quantity,
    List<Map<String, dynamic>> sourceLots = const [],
  }) async {
    if (locationId == null || quantity <= 0 || !await warehouseBinsEnabled()) return;
    final location = await assertLocationInWarehouse(locationId, warehouseId);
    if (location!['is_default'] == 1) return;
    var rest = quantity;
    for (final lot in sourceLots) {
      final moved = (lot['quantity'] as num).toDouble();
      final dest = await (select(productBatches)
            ..where((b) =>
                b.productId.equals(productId) &
                b.warehouseId.equals(warehouseId) &
                b.batchNumber.equals(lot['batchNumber'] as String) &
                b.expiryDate.equals(lot['expiryDate'] as DateTime))
            ..limit(1))
          .getSingleOrNull();
      if (dest == null || moved <= 0) continue;
      await _bumpLocationStock(productId, warehouseId, locationId, dest.id, moved);
      rest -= moved;
    }
    if (rest > 0.000001) {
      await _bumpLocationStock(productId, warehouseId, locationId, null, rest);
    }
    await syncDefaultBinStock(productId, warehouseId);
  }

  /// After an outbound warehouse leg that did not touch bins itself (voucher
  /// issues): takes [quantity] out of [locationId] when bins are on and the
  /// location is not DEFAULT, then re-derives the DEFAULT bin.
  Future<void> takeStockFromLocation({
    required int productId,
    required int warehouseId,
    required int? locationId,
    required double quantity,
  }) async {
    if (locationId == null || quantity <= 0 || !await warehouseBinsEnabled()) return;
    final location = await assertLocationInWarehouse(locationId, warehouseId);
    if (location!['is_default'] == 1) return;
    final rows = await customSelect(
      'SELECT id, quantity FROM location_stock WHERE product_id = ? '
      'AND warehouse_id = ? AND location_id = ? AND quantity > 0 '
      'ORDER BY CASE WHEN batch_id IS NULL THEN 0 ELSE 1 END, id',
      variables: [Variable<int>(productId), Variable<int>(warehouseId),
        Variable<int>(locationId)],
    ).get();
    var rest = quantity;
    final now = _dmNow();
    for (final row in rows) {
      if (rest <= 0.000001) break;
      final have = (row.data['quantity'] as num).toDouble();
      final taken = rest < have ? rest : have;
      await customUpdate(
        'UPDATE location_stock SET quantity = quantity - ?, updated_at = ?, '
        'last_modified_at = ?, row_version = row_version + 1 WHERE id = ?',
        variables: [Variable<double>(taken), Variable<int>(now), Variable<int>(now),
          Variable<int>((row.data['id'] as num).toInt())],
      );
      _locationStockChanged();
      rest -= taken;
    }
    if (rest > 0.000001) throw StateError('رصيد الموقع لا يكفي للصرف.');
    await syncDefaultBinStock(productId, warehouseId);
  }

  /// Stamps `stock_movements.location_id` on the movement written under
  /// [eventGid] (see `adjustStock(adjustmentEventGid: …)`).
  Future<void> stampMovementLocation(String eventGid, int? locationId) async {
    if (locationId == null) return;
    await customUpdate(
      'UPDATE stock_movements SET location_id = ? WHERE global_id = ?',
      variables: [Variable<int>(locationId), Variable<String>(eventGid)],
      updates: {stockMovements},
    );
  }

  Future<void> _bumpLocationStock(int productId, int warehouseId, int locationId,
      int? batchId, double quantity) async {
    final existing = await customSelect(
      'SELECT id FROM location_stock WHERE product_id = ? AND warehouse_id = ? '
      'AND location_id = ? AND ${batchId == null ? 'batch_id IS NULL' : 'batch_id = ?'}',
      variables: [Variable<int>(productId), Variable<int>(warehouseId),
        Variable<int>(locationId), if (batchId != null) Variable<int>(batchId)],
    ).getSingleOrNull();
    final now = _dmNow();
    if (existing == null) {
      await _dmInsert('location_stock', {
        'product_id': productId, 'warehouse_id': warehouseId,
        'location_id': locationId, 'batch_id': batchId,
        'quantity': quantity, 'updated_at': now,
      });
      _locationStockChanged();
      return;
    }
    await customUpdate(
      'UPDATE location_stock SET quantity = quantity + ?, updated_at = ?, '
      'last_modified_at = ?, row_version = row_version + 1 WHERE id = ?',
      variables: [Variable<double>(quantity), Variable<int>(now), Variable<int>(now),
        Variable<int>((existing.data['id'] as num).toInt())],
    );
    _locationStockChanged();
  }
}
