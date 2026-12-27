// What the sale catalog shows, for the quick sale's grid and the shared catalog.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart' show Category;
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/logic/pos_catalog_rules.dart';

ProductEntity _product(int id,
        {int? category, String type = 'general', int? warehouse, bool active = true}) =>
    ProductEntity(
      id: id,
      code: 'P$id',
      name: 'p$id',
      categoryId: category,
      salePrice: 1,
      costPrice: 1,
      currentStock: 1,
      minStock: 0,
      productType: type,
      warehouseId: warehouse,
      isActive: active,
    );

Category _category(int id,
        {bool locked = false, bool excluded = false, bool inPos = true}) =>
    Category(
      id: id,
      name: 'c$id',
      color: '#000000',
      sortOrder: 0,
      isActive: true,
      isLocked: locked,
      isExcluded: excluded,
      showInPos: inPos,
      isSystemDefault: false,
      isGlobal: true,
      rowVersion: 0,
    );

void main() {
  test('groups: only real ones the till may sell from', () {
    final groups = posCatalogGroups([
      _category(1),
      _category(2, locked: true),
      _category(3, excluded: true),
      _category(4, inPos: false),
      _category(5),
    ]);
    expect(groups.map((g) => g.id), [1, 5]);
  });

  test('raw materials, services and other warehouses show to a search only; '
      'a stopped item never', () {
    final cases = {
      _product(1): (true, true),
      _product(2, type: 'raw_material'): (false, true),
      _product(3, type: 'service'): (false, true),
      _product(4, warehouse: 9): (false, true),
      _product(5, warehouse: 7): (true, true),
      _product(6, active: false): (false, false),
    };
    for (final MapEntry(key: p, value: (browse, search)) in cases.entries) {
      expect(posCatalogShows(p, warehouseId: 7), browse, reason: p.name);
      expect(posCatalogShows(p, warehouseId: 7, searchHit: true), search,
          reason: p.name);
    }
  });

  test('an item of a sub-group with its own heading is not repeated', () {
    final groups = [_category(1), _category(2)];
    final products = [
      _product(1, category: 1),
      _product(2, category: 2),
      _product(3, category: 8),
      _product(4),
    ];
    expect(posCatalogProductsOf(groups[0], groups, products).map((p) => p.id),
        [1, 3, 4]);
    expect(posCatalogProductsOf(groups[1], groups, products).map((p) => p.id),
        [2, 3, 4]);
  });
}
