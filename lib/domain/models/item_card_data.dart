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

class ItemBarcodeRow {
  const ItemBarcodeRow({required this.id, required this.barcode});

  final int id;
  final String barcode;
}

class ItemUnitRow {
  const ItemUnitRow({
    this.id,
    required this.name,
    this.barcode,
    required this.factor,
    required this.salePrice,
    this.isBase = false,
  });

  final int? id;
  final String name;
  final String? barcode;
  final double factor;
  final double salePrice;
  final bool isBase;
}

class ItemLocationRow {
  const ItemLocationRow({
    this.warehouseId,
    this.locationId,
    required this.warehouseName,
    required this.code,
    this.locationName,
    this.isPrimary = false,
    this.active = true,
  });

  final int? warehouseId;
  final int? locationId;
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
    this.barcodeRows = const [],
    this.nameEn,
    this.brand,
    this.reorderPoint,
    this.egsCode,
    this.gpcCode,
    this.itemTaxType,
    this.itemTaxSubtype,
  });

  /// Extra barcodes with their row ids (for removal).
  final List<ItemBarcodeRow> barcodeRows;

  /// Columns that are not on [ProductEntity] (`products.name_en`, `brand`,
  /// `reorder_point`, and the e-invoice codes).
  final String? nameEn;
  final String? brand;
  final double? reorderPoint;
  final String? egsCode;
  final String? gpcCode;
  final String? itemTaxType;
  final String? itemTaxSubtype;

  final ProductEntity product;
  final String? unitName;
  final List<ItemWarehouseRow> warehouses;
  final List<ItemUnitRow> units;

  /// الباركوداتُ الإضافيّة (الأساسيّ على [product]).
  final List<String> barcodes;
  final List<ItemLocationRow> locations;

  double get stockTotal => warehouses.fold(0, (sum, w) => sum + w.quantity);

  /// SEC-4: نسخةٌ مقصورةٌ على المستودعات المسموحة ([readable] `null` = بلا حصر):
  /// أرصدةُ المستودعات ومواقعُها خارجَ النطاق تسقط، فيُحسب [stockTotal] من
  /// النطاق وحده.
  ItemCardData scopedTo(Set<int>? readable) {
    if (readable == null) return this;
    return ItemCardData(
      product: product,
      unitName: unitName,
      warehouses: [
        for (final w in warehouses)
          if (readable.contains(w.warehouseId)) w,
      ],
      units: units,
      barcodes: barcodes,
      locations: [
        for (final l in locations)
          if (l.warehouseId == null || readable.contains(l.warehouseId)) l,
      ],
      barcodeRows: barcodeRows,
      nameEn: nameEn,
      brand: brand,
      reorderPoint: reorderPoint,
      egsCode: egsCode,
      gpcCode: gpcCode,
      itemTaxType: itemTaxType,
      itemTaxSubtype: itemTaxSubtype,
    );
  }
}
