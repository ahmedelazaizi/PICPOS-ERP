import '../../services/client_write_interceptor.dart';
import '../database/database.dart';

/// تعيين مواقع صنفٍ داخل مستودعٍ (الاستبدال الكامل لقائمة المواقع).
abstract class ProductLocationsRepository {
  /// يستبدل مواقع [productId] في [warehouseId] بـ[locations]؛ قائمة فارغة تمسح
  /// التعيين. الأول الرئيسي إن لم يُحدَّد رئيسي.
  Future<void> replace({
    required int productId,
    required int warehouseId,
    required List<({int locationId, bool isPrimary})> locations,
  });
}

/// الوضع المستقل: الـDAO المحلي (التحقق من أن الموقع في المستودع داخل الـDAO).
class DaoProductLocationsRepository implements ProductLocationsRepository {
  DaoProductLocationsRepository(this._db);

  final AppDatabase _db;

  @override
  Future<void> replace({
    required int productId,
    required int warehouseId,
    required List<({int locationId, bool isPrimary})> locations,
  }) async {
    final keep = {for (final l in locations) l.locationId};
    final current = await _db.productLocations(
      productId,
      warehouseId: warehouseId,
    );
    for (final row in current) {
      final id = (row['location_id'] as num).toInt();
      if (!keep.contains(id)) {
        await _db.unassignProductLocation(
          productId: productId,
          warehouseId: warehouseId,
          locationId: id,
        );
      }
    }
    for (final l in locations) {
      await _db.assignProductLocation(
        productId: productId,
        warehouseId: warehouseId,
        locationId: l.locationId,
        isPrimary: l.isPrimary,
      );
    }
  }
}

/// نقطة الاتصال بالخادم (قابلة للاستبدال في الاختبار).
typedef AssignProductLocationsRemote =
    Future<bool> Function({
      required int productId,
      required int warehouseId,
      required List<Map<String, dynamic>> locations,
    });

/// وضع العميل/المرآة: الخادم أولاً عبر المعترض، والمحلي احتياطٌ إن لم يُوجَّه.
class ClientProductLocationsRepository implements ProductLocationsRepository {
  ClientProductLocationsRepository(
    this._local, {
    AssignProductLocationsRemote? remote,
  }) : _remote = remote ?? ClientWriteInterceptor.assignProductLocations;

  final ProductLocationsRepository _local;
  final AssignProductLocationsRemote _remote;

  @override
  Future<void> replace({
    required int productId,
    required int warehouseId,
    required List<({int locationId, bool isPrimary})> locations,
  }) async {
    final handled = await _remote(
      productId: productId,
      warehouseId: warehouseId,
      locations: [
        for (final l in locations)
          {'locationId': l.locationId, 'isPrimary': l.isPrimary},
      ],
    );
    if (!handled) {
      await _local.replace(
        productId: productId,
        warehouseId: warehouseId,
        locations: locations,
      );
    }
  }
}
