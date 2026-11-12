import '../../services/client_write_interceptor.dart';
import '../database/database_barrel.dart' as db;

/// عمود «الموقع» في استيراد/تصدير الأصناف (Excel): رمزُ موقع التخزين داخل
/// مستودع الصفّ. الواجهةُ ضيّقةٌ ليبقى `ExcelService` بلا اعتمادٍ على القاعدة.
abstract class ProductLocationLinker {
  /// رمزُ الموقع (حروفٌ كبيرة) → معرّفُه، للمواقع الحيّة الفعّالة غيرِ
  /// الافتراضيّة في [warehouseId]. استعلامٌ واحد لكلّ مستودع.
  Future<Map<String, int>> locationsByCode(int warehouseId);

  /// productId → الموقعُ الرئيسيّ الحاليّ في المستودع (استعلامٌ واحد).
  Future<Map<int, int>> primaryByProduct(int warehouseId);

  /// يجعل [locationId] الموقعَ الرئيسيّ للصنف في المستودع.
  Future<void> linkPrimary({
    required int productId,
    required int warehouseId,
    required int locationId,
  });

  /// يضع [quantity] من رصيدٍ افتتاحيٍّ استُورد للتوّ في موقعه (لا شيء إن كانت
  /// مواقعُ المخزون غيرَ مفعّلة).
  Future<void> placeStock({
    required int productId,
    required int warehouseId,
    required int locationId,
    required double quantity,
  });

  /// `productId:warehouseId` → رمزُ الموقع الرئيسيّ، لكلّ التخصيصات (استعلامٌ
  /// واحدٌ للتصدير).
  Future<Map<String, String>> primaryCodes();
}

/// تنفيذٌ على الـDAO المحلّيّ؛ وفي وضع العميل يمرّ الربطُ على الخادم عبر
/// `ClientWriteInterceptor.assignProductLocations`.
class DriftProductLocationLinker implements ProductLocationLinker {
  DriftProductLocationLinker(this._db);

  final db.AppDatabase _db;

  @override
  Future<Map<String, int>> locationsByCode(int warehouseId) async {
    final rows = await _db.locationsForWarehouse(warehouseId, activeOnly: true);
    return {
      for (final r in rows)
        if (r['is_default'] != 1)
          (r['bin_code'] as String).trim().toUpperCase(): (r['id'] as num)
              .toInt(),
    };
  }

  @override
  Future<Map<int, int>> primaryByProduct(int warehouseId) async => {
    for (final e in (await _db.primaryLocations(warehouseId)).entries)
      e.key: (e.value['location_id'] as num).toInt(),
  };

  @override
  Future<void> linkPrimary({
    required int productId,
    required int warehouseId,
    required int locationId,
  }) async {
    final routed = await ClientWriteInterceptor.assignProductLocations(
      productId: productId,
      warehouseId: warehouseId,
      locations: [
        {'locationId': locationId, 'isPrimary': true},
      ],
    );
    if (routed) return;
    await _db.assignProductLocation(
      productId: productId,
      warehouseId: warehouseId,
      locationId: locationId,
      isPrimary: true,
    );
  }

  @override
  Future<void> placeStock({
    required int productId,
    required int warehouseId,
    required int locationId,
    required double quantity,
  }) => _db.placeStockInLocation(
    productId: productId,
    warehouseId: warehouseId,
    locationId: locationId,
    quantity: quantity,
  );

  @override
  Future<Map<String, String>> primaryCodes() async {
    final rows = await _db
        .customSelect(
          'SELECT pl.product_id, pl.warehouse_id, l.bin_code '
          'FROM product_locations pl '
          'JOIN warehouse_locations l ON l.id = pl.location_id '
          'WHERE pl.is_primary = 1 AND pl.deleted_at IS NULL '
          'AND l.deleted_at IS NULL AND l.is_default = 0',
        )
        .get();
    return {
      for (final r in rows)
        '${r.data['product_id']}:${r.data['warehouse_id']}':
            r.data['bin_code'] as String,
    };
  }
}
