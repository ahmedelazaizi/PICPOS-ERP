part of '../database.dart';

/// Keeps the DEFAULT bin as a projection of the warehouse and lot ledgers.
/// Called inside the posting transaction, never posts its own stock or GL.
extension BinStockLedger on AppDatabase {
  /// `location_stock` is a raw table, so `updates:` cannot name it.
  void _locationStockChanged() =>
      notifyUpdates({const TableUpdate('location_stock')});

  /// Consume one lot across active bins in bin-code order, then location id.
  /// Unlocated stock uses the null-batch row; shortages abort the posting.
  ///
  /// [locationId] restricts the issue to ONE location (a transfer/issue that
  /// names its source bin); a shortage there aborts the posting.
  Future<void> deductIssuedBinStock(
      int productId, int warehouseId, int? batchId, double quantity,
      {int? locationId}) async {
    final rows = await customSelect(
      'SELECT s.id, s.quantity FROM location_stock s '
      'JOIN warehouse_locations l ON l.id = s.location_id '
      'WHERE s.product_id = ? AND s.warehouse_id = ? '
      'AND ${batchId == null ? 's.batch_id IS NULL' : 's.batch_id = ?'} '
      '${locationId == null ? '' : 'AND s.location_id = ? '}'
      'AND l.is_active = 1 AND s.quantity > 0 '
      'ORDER BY l.bin_code, l.id',
      variables: [Variable<int>(productId), Variable<int>(warehouseId),
        if (batchId != null) Variable<int>(batchId),
        if (locationId != null) Variable<int>(locationId)],
    ).get();
    var remaining = quantity;
    for (final row in rows) {
      if (remaining <= 0.000001) break;
      final available = (row.data['quantity'] as num).toDouble();
      final taken = remaining < available ? remaining : available;
      await customUpdate(
        'UPDATE location_stock SET quantity = quantity - ?, '
        'updated_at = ?, last_modified_at = ?, row_version = row_version + 1 '
        'WHERE id = ?',
        variables: [Variable<double>(taken), Variable<int>(_dmNow()),
          Variable<int>(_dmNow()), Variable<int>((row.data['id'] as num).toInt())],
      );
      _locationStockChanged();
      remaining -= taken;
    }
    if (remaining > 0.000001) {
      throw StateError('رصيد المواقع للدفعة لا يكفي للصرف.');
    }
  }

  Future<void> syncDefaultBinStock(int productId, int warehouseId) async {
    final location = await customSelect(
      'SELECT id FROM warehouse_locations WHERE warehouse_id = ? '
      'AND is_default = 1 LIMIT 1',
      variables: [Variable<int>(warehouseId)],
    ).getSingleOrNull();
    final locationId = location == null
        ? await _dmInsert('warehouse_locations', {
            'warehouse_id': warehouseId,
            'bin_code': 'DEFAULT',
            'barcode': await defaultBinBarcode(warehouseId),
            'is_default': 1,
          })
        : (location.data['id'] as num).toInt();
    final balance = await customSelect(
      'SELECT quantity, reserved_quantity FROM inventory_balances '
      'WHERE product_id = ? AND warehouse_id = ?',
      variables: [Variable<int>(productId), Variable<int>(warehouseId)],
    ).getSingleOrNull();
    if (balance == null) return;
    final batches = await customSelect(
      'SELECT id, quantity FROM product_batches WHERE product_id = ? '
      'AND warehouse_id = ? AND quantity <> 0',
      variables: [Variable<int>(productId), Variable<int>(warehouseId)],
    ).get();
    final current = await customSelect(
      'SELECT id, batch_id FROM location_stock WHERE product_id = ? '
      'AND warehouse_id = ? AND location_id = ?',
      variables: [Variable<int>(productId), Variable<int>(warehouseId), Variable<int>(locationId)],
    ).get();
    final otherBins = await customSelect(
      'SELECT batch_id, SUM(quantity) AS quantity FROM location_stock '
      'WHERE product_id = ? AND warehouse_id = ? AND location_id <> ? '
      'GROUP BY batch_id',
      variables: [Variable<int>(productId), Variable<int>(warehouseId), Variable<int>(locationId)],
    ).get();
    final outside = <int?, double>{
      for (final row in otherBins)
        (row.data['batch_id'] as num?)?.toInt():
            (row.data['quantity'] as num).toDouble(),
    };
    final batchQuantities = <int?, double>{
      for (final batch in batches)
        (batch.data['id'] as num).toInt():
            (batch.data['quantity'] as num).toDouble() -
            (outside[(batch.data['id'] as num).toInt()] ?? 0),
    };
    batchQuantities[null] = (balance.data['quantity'] as num).toDouble() -
        batches.fold<double>(0, (sum, batch) =>
            sum + (batch.data['quantity'] as num).toDouble()) -
        (outside[null] ?? 0);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final row in current) {
      final batchId = (row.data['batch_id'] as num?)?.toInt();
      final quantity = batchQuantities.remove(batchId) ?? 0;
      await customUpdate(
        'UPDATE location_stock SET quantity = ?, reserved_quantity = ?, '
        'updated_at = ?, last_modified_at = ?, row_version = row_version + 1 '
        'WHERE id = ?',
        variables: [
          Variable<double>(quantity),
          Variable<double>(batchId == null
              ? (balance.data['reserved_quantity'] as num).toDouble() : 0),
          Variable<int>(now), Variable<int>(now),
          Variable<int>((row.data['id'] as num).toInt()),
        ],
      );
      _locationStockChanged();
    }
    for (final entry in batchQuantities.entries) {
      if (entry.value == 0) continue;
      await _dmInsert('location_stock', {
        'product_id': productId,
        'warehouse_id': warehouseId,
        'location_id': locationId,
        'batch_id': entry.key,
        'quantity': entry.value,
        'reserved_quantity': entry.key == null
            ? (balance.data['reserved_quantity'] as num).toDouble() : 0.0,
        'updated_at': now,
      });
      _locationStockChanged();
    }
  }

  /// Moves bin stock inside ONE warehouse (zero-net for warehouse and GL).
  Future<void> moveStockBetweenBins({
    required int fromLocationId,
    required int toLocationId,
    required int productId,
    required double quantity,
    int? batchId,
  }) async {
    if (quantity <= 0) throw ArgumentError.value(quantity, 'quantity');
    if (await getSettingValue('warehouse_bins_enabled') != 'true') {
      throw StateError('فعّل مواقع التخزين بعد تسوية الفروقات أولاً.');
    }
    await transaction(() async {
      // قرار المحاسب 2026-11-28 م5: حركتا `bin_move` حركةُ مخزون فلا تُكتبان في فترة مقفلة.
      await assertPeriodNotClosed(DateTime.now(), operation: 'نقل مخزون بين المواقع');
      final locations = await customSelect(
        'SELECT id, warehouse_id, is_active FROM warehouse_locations '
        'WHERE id IN (?, ?)',
        variables: [Variable<int>(fromLocationId), Variable<int>(toLocationId)],
      ).get();
      if (locations.length != 2 || fromLocationId == toLocationId ||
          locations.any((row) => row.data['is_active'] != 1)) {
        throw StateError('موقع تخزين غير صالح.');
      }
      final warehouseId = (locations.first.data['warehouse_id'] as num).toInt();
      if (locations.any((row) => row.data['warehouse_id'] != warehouseId)) {
        throw StateError('نقل المواقع لا يغير المخزن.');
      }
      final source = await customSelect(
        'SELECT id, quantity FROM location_stock WHERE location_id = ? '
        'AND product_id = ? AND ${batchId == null ? 'batch_id IS NULL' : 'batch_id = ?'}',
        variables: [Variable<int>(fromLocationId), Variable<int>(productId),
          if (batchId != null) Variable<int>(batchId)],
      ).getSingleOrNull();
      if (source == null || (source.data['quantity'] as num).toDouble() < quantity) {
        throw StateError('رصيد الموقع لا يكفي للنقل.');
      }
      final target = await customSelect(
        'SELECT id FROM location_stock WHERE location_id = ? '
        'AND product_id = ? AND ${batchId == null ? 'batch_id IS NULL' : 'batch_id = ?'}',
        variables: [Variable<int>(toLocationId), Variable<int>(productId),
          if (batchId != null) Variable<int>(batchId)],
      ).getSingleOrNull();
      final now = _dmNow();
      await customUpdate(
        'UPDATE location_stock SET quantity = quantity - ?, '
        'updated_at = ?, last_modified_at = ?, row_version = row_version + 1 '
        'WHERE id = ?',
        variables: [Variable<double>(quantity), Variable<int>(now),
          Variable<int>(now), Variable<int>((source.data['id'] as num).toInt())],
      );
      _locationStockChanged();
      if (target == null) {
        await _dmInsert('location_stock', {
          'product_id': productId, 'warehouse_id': warehouseId,
          'location_id': toLocationId, 'batch_id': batchId,
          'quantity': quantity, 'updated_at': now,
        });
      } else {
        await customUpdate(
          'UPDATE location_stock SET quantity = quantity + ?, '
          'updated_at = ?, last_modified_at = ?, row_version = row_version + 1 '
          'WHERE id = ?',
          variables: [Variable<double>(quantity), Variable<int>(now),
            Variable<int>(now), Variable<int>((target.data['id'] as num).toInt())],
        );
      }
      _locationStockChanged();
      final balance = await customSelect(
        'SELECT quantity FROM inventory_balances WHERE product_id = ? '
        'AND warehouse_id = ?',
        variables: [Variable<int>(productId), Variable<int>(warehouseId)],
      ).getSingle();
      for (final (locationId, signed) in
          [(fromLocationId, -quantity), (toLocationId, quantity)]) {
        final movementId = await createStockMovement(
          StockMovementsCompanion.insert(
            productId: productId, warehouseId: warehouseId,
            movementType: 'bin_move', quantity: signed,
            balanceAfter: (balance.data['quantity'] as num).toDouble(),
          ),
        );
        await customUpdate(
          'UPDATE stock_movements SET location_id = ?, batch_id = ? WHERE id = ?',
          variables: [Variable<int>(locationId), Variable<int>(batchId),
            Variable<int>(movementId)],
          updates: {stockMovements},
        );
      }
    });
  }
}
