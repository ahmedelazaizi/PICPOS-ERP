// واجهةٌ رفيعةٌ لقراءة/كتابة المستودعات ومواقعها (شجرة المواقع).
//
// الشاشاتُ لا تلمس `AppDatabase` مباشرةً: في الوضع المستقلّ تُنفَّذ الواجهةُ
// بالـDAO المحلّيّ (`DaoWarehouseLocationsRepository`)، وفي وضع الخادم يُركَّب
// عليها معترِضٌ يرسل الكتابةَ إلى الـAPI (عملُ مسار P2b) دون تغيير الشاشات.
import '../../data/database/database.dart'
    show Warehouse, WarehouseLocationNode;

/// مسوّدةُ موقعٍ للإضافة (id فارغ) أو التعديل.
class LocationDraft {
  const LocationDraft({
    this.id,
    required this.warehouseId,
    required this.code,
    this.name,
    this.type,
    this.parentId,
    this.notes,
    this.globalId,
  });

  final int? id;
  final int warehouseId;
  final String code;
  final String? name;

  /// أحدُ `kWarehouseLocationTypes` أو null.
  final String? type;
  final int? parentId;
  final String? notes;

  /// Client-minted id so the server row and the local row are one row.
  final String? globalId;
}

/// مسوّدةُ مستودعٍ للإضافة (id فارغ) أو التعديل.
class WarehouseDraft {
  const WarehouseDraft({
    this.id,
    required this.name,
    this.code,
    this.type = 'general',
    this.address,
    this.notes,
    this.costCenterId,
    this.globalId,
  });

  final int? id;
  final String name;
  final String? code;
  final String type;
  final String? address;
  final String? notes;
  final int? costCenterId;
  final String? globalId;
}

/// أرقامُ بطاقة المستودع.
class WarehouseSummary {
  const WarehouseSummary({
    required this.itemCount,
    required this.stockValue,
    required this.locationCount,
    required this.emptyLocationCount,
  });

  /// أصنافٌ برصيدٍ موجبٍ في المستودع.
  final int itemCount;
  final double stockValue;

  /// المواقعُ الفعّالةُ غيرُ الافتراضيّة.
  final int locationCount;

  /// منها ما لا رصيدَ فيه.
  final int emptyLocationCount;
}

abstract class WarehouseLocationsRepository {
  /// كلُّ المستودعات (الفعّالةُ وغيرُها) بالاسم.
  Future<List<Warehouse>> warehouses();

  Future<Warehouse?> warehouse(int id);

  Future<List<WarehouseLocationNode>> locationTree(
    int warehouseId, {
    bool activeOnly = false,
  });

  /// مجموعُ رصيد كلِّ موقعٍ (location id → quantity).
  Future<Map<int, double>> locationQuantities(int warehouseId);

  Future<WarehouseSummary> summary(int warehouseId);

  Future<int> saveLocation(LocationDraft draft);

  Future<void> setLocationActive(int locationId, bool active);

  Future<int> saveWarehouse(WarehouseDraft draft);

  /// تعطيلُ المستودع الافتراضيّ مرفوضٌ.
  Future<void> setWarehouseActive(int warehouseId, bool active);
}
