// معطياتُ «بطاقة الصنف» للقراءة فقط — صفوفٌ بسيطةٌ بلا أنواع قاعدة البيانات
// ليبنيها الاختبارُ دون قاعدة.
import '../entities/product_entity.dart';

class ItemWarehouseRow {
  const ItemWarehouseRow({
    required this.warehouseId,
    required this.warehouseName,
    required this.quantity,
    this.reserved = 0,
    this.averageCost = 0,
    this.warehousePrice,
  });

  final int warehouseId;
  final String warehouseName;
  final double quantity;
  final double reserved;
  final double averageCost;

  /// سعرُ البيع الخاصّ بالمستودع (`warehouse_prices`) إن وُجد.
  final double? warehousePrice;
}

class ItemUnitRow {
  const ItemUnitRow({
    required this.name,
    this.barcode,
    required this.factor,
    required this.salePrice,
    this.isBase = false,
  });

  final String name;
  final String? barcode;
  final double factor;
  final double salePrice;
  final bool isBase;
}

class ItemLocationRow {
  const ItemLocationRow({
    required this.warehouseName,
    required this.code,
    this.locationName,
    this.isPrimary = false,
    this.active = true,
  });

  final String warehouseName;
  final String code;
  final String? locationName;
  final bool isPrimary;
  final bool active;
}

class ItemCardData {
  const ItemCardData({
    required this.product,
    this.unitName,
    this.warehouses = const [],
    this.units = const [],
    this.barcodes = const [],
    this.locations = const [],
  });

  final ProductEntity product;
  final String? unitName;
  final List<ItemWarehouseRow> warehouses;
  final List<ItemUnitRow> units;

  /// الباركوداتُ الإضافيّة (الأساسيّ على [product]).
  final List<String> barcodes;
  final List<ItemLocationRow> locations;

  double get stockTotal => warehouses.fold(0, (sum, w) => sum + w.quantity);
}
