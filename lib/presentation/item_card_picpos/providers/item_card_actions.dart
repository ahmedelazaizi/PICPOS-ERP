import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/permissions/permission_codes.dart';
import '../../../data/providers/providers.dart';
import '../../../data/repositories/product_locations_repository.dart';
import '../../../domain/entities/product_entity.dart';
import '../../products/providers/products_controller.dart';
import '../../warehouses_picpos/providers/warehouse_locations_providers.dart'
    show warehouseLocationsRepositoryProvider;
import '../../widgets/permission_guard.dart' show hasPermissionWithAdminBypass;
import 'item_card_providers.dart';

/// صلاحيات بطاقة الصنف — نفس أكواد حوار الصنف (admin bypass كالحارس).
class ItemCardPerms {
  const ItemCardPerms({
    this.edit = false,
    this.price = false,
    this.cost = false,
    this.barcode = false,
    this.units = false,
    this.image = false,
    this.expiry = false,
    this.locations = false,
  });

  /// products_edit: الاسم/التصنيف/الباركود/العلَم/الحدّ الأدنى.
  final bool edit;

  /// products_edit + products_price_view: أسعار المستودعات.
  final bool price;
  final bool cost;
  final bool barcode;
  final bool units;
  final bool image;
  final bool expiry;
  final bool locations;

  static ItemCardPerms from(List<String> p) {
    bool has(String c) => hasPermissionWithAdminBypass(p, c);
    final edit = has(PermissionCodes.productsEdit);
    return ItemCardPerms(
      edit: edit,
      price: edit && has(PermissionCodes.productsPriceView),
      cost: has(PermissionCodes.productsCostView),
      barcode: has(PermissionCodes.productsBarcode),
      units: has(PermissionCodes.productsUnits),
      image: has(PermissionCodes.productsImage),
      expiry: has(PermissionCodes.productsExpiry),
      locations: has(PermissionCodes.inventoryEdit),
    );
  }
}

final itemCardPermsProvider = FutureProvider.autoDispose<ItemCardPerms>(
  (ref) async => ItemCardPerms.from(
    await ref.watch(currentUserPermissionsProvider.future),
  ),
);

/// مستودعات النظام (للتسعير: صفٌّ لكل مستودع لا لكل رصيد فقط).
final itemCardWarehousesProvider =
    FutureProvider.autoDispose<List<({int id, String name})>>((ref) async {
      final all = await ref.watch(warehouseLocationsRepositoryProvider).warehouses();
      return [
        for (final w in all)
          if (w.isActive) (id: w.id, name: w.name),
      ];
    });

final itemCardCategoriesProvider =
    FutureProvider.autoDispose<List<({int id, String name})>>((ref) async {
      final cats = await ref.watch(productRepositoryProvider).getCategories();
      return [for (final c in cats) (id: c.id, name: c.name)];
    });

final productLocationsRepositoryProvider =
    Provider<ProductLocationsRepository>((ref) {
      final local = DaoProductLocationsRepository(ref.watch(databaseProvider));
      return ref.watch(isClientModeProvider)
          ? ClientProductLocationsRepository(local)
          : local;
    });

/// نتيجة حفظ: null = نجاح، وإلا نصّ الخطأ (يُعرض للمستخدم).
typedef SaveResult = String?;

/// كتابات بطاقة الصنف. الحقول التي في [ProductEntity] تمرّ على
/// `ProductsController.updateProduct` نفسه الذي يحفظ منه حوار الصنف (تدقيق
/// السعر، وتوجيه الخادم في وضع العميل، والمزامنة)، ولا يُرسَل إلا ما تغيّر.
class ItemCardActions {
  ItemCardActions(this._ref);

  final Ref _ref;

  void _refresh(int productId) => _ref.invalidate(itemCardDataProvider(productId));

  /// يحفظ ما تغيّر في [p]. [categoryId] يُقارَن بالحالي؛ الباركود الفارغ لا يمسح.
  Future<SaveResult> saveCore(
    ProductEntity p, {
    String? name,
    int? categoryId,
    String? barcode,
    double? minStock,
    bool? isActive,
    bool? trackInventory,
    bool? allowNegativeSale,
    bool? trackExpiry,
    Uint8List? imageData,
  }) async {
    final n = name?.trim();
    if (n != null && n.isEmpty) return 'name';
    final b = barcode?.trim();
    final repo = _ref.read(productRepositoryProvider);
    if (b != null && b.isNotEmpty && b != p.barcode) {
      if (await repo.barcodeExists(b, excludeProductId: p.id)) return 'barcode';
    }
    final updated = p.copyWith(
      name: (n != null && n != p.name) ? n : null,
      categoryId: (categoryId != null && categoryId != p.categoryId)
          ? categoryId
          : null,
      barcode: (b != null && b.isNotEmpty && b != p.barcode) ? b : null,
      minStock: (minStock != null && minStock != p.minStock) ? minStock : null,
      isActive: (isActive != null && isActive != p.isActive) ? isActive : null,
      trackInventory:
          (trackInventory != null && trackInventory != p.trackInventory)
          ? trackInventory
          : null,
      allowNegativeSale:
          (allowNegativeSale != null && allowNegativeSale != p.allowNegativeSale)
          ? allowNegativeSale
          : null,
      trackExpiry: (trackExpiry != null && trackExpiry != p.trackExpiry)
          ? trackExpiry
          : null,
      imageData: imageData,
    );
    // The controller is autoDispose: hold it for the duration of the save (the
    // products screen is not mounted here to keep it alive).
    final hold = _ref.listen(productsControllerProvider, (_, _) {});
    final bool ok;
    try {
      ok = await _ref
          .read(productsControllerProvider.notifier)
          .updateProduct(updated);
    } finally {
      hold.close();
    }
    if (!ok) return 'save';
    _refresh(p.id);
    return null;
  }

  /// `name_en` / `brand` / `reorder_point`: لا يعرفها مسار الصنف ولا الخادم،
  /// فتُكتب محلياً **في الوضع المستقل فقط** (في وضع العميل تُقفل في الواجهة كي لا
  /// تُمحى بسحب المزامنة).
  Future<SaveResult> saveExtras(
    int productId, {
    String? nameEn,
    String? brand,
    double? reorderPoint,
  }) async {
    if (_ref.read(isClientModeProvider)) return 'client';
    final db = _ref.read(databaseProvider);
    String? clean(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    await (db.update(db.products)..where((t) => t.id.equals(productId))).write(
      ProductsCompanion(
        nameEn: Value(clean(nameEn)),
        brand: Value(clean(brand)),
        reorderPoint: Value(reorderPoint),
      ),
    );
    db.invalidateProductCache(productId);
    _refresh(productId);
    return null;
  }

  Future<SaveResult> saveWarehousePrice(
    int productId,
    int warehouseId,
    double salePrice,
  ) async {
    if (salePrice < 0) return 'price';
    final repo = _ref.read(productRepositoryProvider);
    final existing = await repo.getWarehousePrice(productId, warehouseId);
    await repo.upsertWarehousePrice(
      productId: productId,
      warehouseId: warehouseId,
      salePrice: salePrice,
      costPrice: existing?.costPrice ?? 0,
      wholesalePrice: existing?.wholesalePrice ?? 0,
    );
    _refresh(productId);
    return null;
  }

  Future<SaveResult> addBarcode(int productId, String barcode) async {
    final b = barcode.trim();
    if (b.isEmpty) return 'barcode';
    final repo = _ref.read(productRepositoryProvider);
    if (await repo.barcodeExists(b, excludeProductId: productId)) {
      return 'barcode';
    }
    await repo.insertProductBarcode(productId, b);
    _refresh(productId);
    return null;
  }

  Future<void> removeBarcode(int productId, int barcodeId) async {
    await _ref.read(databaseProvider).deleteProductBarcode(barcodeId);
    _refresh(productId);
  }

  Future<SaveResult> saveUnit(
    int productId,
    int unitId, {
    required double factor,
    required double salePrice,
  }) async {
    if (factor <= 0 || salePrice < 0) return 'unit';
    final repo = _ref.read(productRepositoryProvider);
    final units = await repo.getProductUnits(productId);
    final u = units.where((x) => x.id == unitId).firstOrNull;
    if (u == null) return 'unit';
    await repo.updateProductUnit(
      u.copyWith(quantityInBase: factor, salePrice: salePrice),
    );
    _refresh(productId);
    return null;
  }

  Future<void> replaceLocations(
    int productId,
    int warehouseId,
    List<({int locationId, bool isPrimary})> locations,
  ) async {
    await _ref
        .read(productLocationsRepositoryProvider)
        .replace(
          productId: productId,
          warehouseId: warehouseId,
          locations: locations,
        );
    _refresh(productId);
  }
}

final itemCardActionsProvider = Provider.autoDispose<ItemCardActions>(
  ItemCardActions.new,
);
