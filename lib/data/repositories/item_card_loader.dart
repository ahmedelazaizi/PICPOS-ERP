import 'package:drift/drift.dart';

import '../../domain/models/item_card_data.dart';
import '../../domain/entities/product_entity.dart';
import '../database/database.dart';

/// يجمع معطياتِ بطاقة الصنف من الجداول الموجودة (قراءةٌ فقط):
/// `inventory_balances` + `warehouse_prices` + `product_units` +
/// `product_barcodes` + `product_locations`.
Future<ItemCardData> loadItemCardData(
  AppDatabase db,
  ProductEntity product,
) async {
  final id = product.id;
  final names = {
    for (final w in await db.select(db.warehouses).get()) w.id: w.name,
  };
  final prices = {
    for (final p in await (db.select(
      db.warehousePrices,
    )..where((p) => p.productId.equals(id) & p.deletedAt.isNull())).get())
      p.warehouseId: p.salePrice,
  };
  final balances = await (db.select(
    db.inventoryBalances,
  )..where((b) => b.productId.equals(id))).get();
  final seen = <int>{};
  final rows = <ItemWarehouseRow>[
    for (final b in balances)
      if (seen.add(b.warehouseId))
        ItemWarehouseRow(
          warehouseId: b.warehouseId,
          warehouseName: names[b.warehouseId] ?? '#${b.warehouseId}',
          quantity: b.quantity,
          reserved: b.reservedQuantity,
          averageCost: b.averageCost,
          warehousePrice: prices[b.warehouseId],
        ),
  ];
  final units =
      await (db.select(db.productUnits)
            ..where((u) => u.productId.equals(id))
            ..orderBy([(u) => OrderingTerm.asc(u.sortOrder)]))
          .get();
  final barcodes = await (db.select(
    db.productBarcodes,
  )..where((b) => b.productId.equals(id) & b.deletedAt.isNull())).get();
  final locations = await db.productLocations(id);
  final baseUnit = (await db.getBaseUnitNameMap())[id];
  final row = await (db.select(
    db.products,
  )..where((p) => p.id.equals(id))).getSingleOrNull();
  return ItemCardData(
    product: product,
    unitName: baseUnit,
    warehouses: rows,
    units: [
      for (final u in units)
        ItemUnitRow(
          id: u.id,
          name: u.unitName,
          barcode: u.barcode,
          factor: u.quantityInBase,
          salePrice: u.salePrice,
          isBase: u.isBaseUnit,
        ),
    ],
    barcodes: [for (final b in barcodes) b.barcode],
    barcodeRows: [
      for (final b in barcodes) ItemBarcodeRow(id: b.id, barcode: b.barcode),
    ],
    nameEn: row?.nameEn,
    brand: row?.brand,
    reorderPoint: row?.reorderPoint,
    egsCode: row?.egsCode,
    gpcCode: row?.gpcCode,
    itemTaxType: row?.itemTaxType,
    itemTaxSubtype: row?.itemTaxSubtype,
    locations: [
      for (final l in locations)
        ItemLocationRow(
          warehouseId: (l['warehouse_id'] as num?)?.toInt(),
          locationId: (l['location_id'] as num?)?.toInt(),
          warehouseName: l['warehouse_name'] as String? ?? '',
          code: l['bin_code'] as String? ?? '',
          locationName: l['location_name'] as String?,
          isPrimary: l['is_primary'] == 1,
          active: l['location_active'] == 1,
        ),
    ],
  );
}
