// قواعدُ ظهور الأصناف في قائمة البيع — مصدرٌ واحدٌ لـ`ProductGrid` و`PosCatalog`.
import '../../../data/providers/providers.dart' show Category;
import '../../../domain/entities/product_entity.dart';

/// المجموعاتُ التي تُعرَض في نقطة البيع. لا «الكل» بينها.
List<Category> posCatalogGroups(Iterable<Category> categories) => [
      for (final c in categories)
        if (!c.isLocked && !c.isExcluded && c.showInPos) c,
    ];

/// هل يظهر الصنف؟ الموقوفُ لا يظهر أبداً. والموادُّ الخامّ والخدمات وأصنافُ
/// مستودعٍ آخر لا تظهر إلا لمن بحث عنها ([searchHit]).
bool posCatalogShows(
  ProductEntity product, {
  int? warehouseId,
  bool searchHit = false,
}) {
  if (!product.isActive) return false;
  if (searchHit) return true;
  if (product.productType == 'raw_material' ||
      product.productType == 'service') {
    return false;
  }
  return warehouseId == null ||
      product.warehouseId == null ||
      product.warehouseId == warehouseId;
}

/// أصنافُ [group] تحت عنوانها. صنفٌ في مجموعةٍ فرعيّةٍ لها عنوانُها يظهر هناك
/// وحدَه، فلا يتكرّر.
List<ProductEntity> posCatalogProductsOf(
  Category group,
  List<Category> groups,
  List<ProductEntity> products, {
  int? warehouseId,
}) {
  final others = {
    for (final g in groups)
      if (g.id != group.id) g.id,
  };
  return [
    for (final p in products)
      if (posCatalogShows(p, warehouseId: warehouseId) &&
          !others.contains(p.categoryId))
        p,
  ];
}
