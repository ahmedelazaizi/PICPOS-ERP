// POS-1 (3): كمية بطاقة الصنف حسب التصنيف — الافتراضي إظهار، والإخفاء
// للتصنيف المحدد فقط، والصنف بلا تصنيف يظهر، والكسور لا تُقرَّب. ومعها بطاقة
// الإعداد التي تكتب المفتاح.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/core/permissions/permission_codes.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/data/providers/stock_visibility_providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/pos/widgets/product_card.dart';
import 'package:picpos_erp/presentation/settings_picpos/widgets/category_stock_visibility_card.dart';

import '../scenarios/scenario_world.dart';

ProductEntity _product(int id, int? categoryId, double stock) => ProductEntity(
      id: id,
      code: 'P$id',
      name: 'صنف $id',
      categoryId: categoryId,
      salePrice: 10,
      costPrice: 4,
      currentStock: stock,
      minStock: 0,
      trackInventory: true,
    );

void main() {
  test('card quantity keeps fractions and drops trailing zeros', () {
    expect(formatCardStock(2.5), '2.5');
    expect(formatCardStock(0.125), '0.125');
    expect(formatCardStock(10), '10');
    expect(formatCardStock(0), '0');
    expect(formatCardStock(-1.5), '-1.5');
  });

  test('a broken or empty setting hides nothing', () {
    expect(decodeStockHiddenCategories(null), isEmpty);
    expect(decodeStockHiddenCategories(''), isEmpty);
    expect(decodeStockHiddenCategories('not json'), isEmpty);
    expect(decodeStockHiddenCategories('{"a":1}'), isEmpty);
  });

  testWidgets('switching a category off hides only its cards', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ScenarioWorld world;
    late Category drinks;
    late Category sweets;
    await tester.runAsync(() async {
      world = await ScenarioWorld.create();
      Future<Category> category(String name) async {
        final id = await world.db
            .into(world.db.categories)
            .insert(CategoriesCompanion.insert(name: name));
        return (world.db.select(world.db.categories)
              ..where((c) => c.id.equals(id)))
            .getSingle();
      }

      drinks = await category('مشروبات');
      sweets = await category('حلويات');
    });
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(world.db),
      allCategoriesProvider
          .overrideWith((ref) => Stream.value([drinks, sweets])),
      hasPermissionProvider(PermissionCodes.settingsPosEdit)
          .overrideWith((ref) async => true),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const CategoryStockVisibilityCard(),
              SizedBox(
                height: 220,
                child: Row(
                  children: [
                    for (final p in [
                      _product(1, drinks.id, 2.5),
                      _product(2, sweets.id, 7),
                      _product(3, null, 9),
                    ])
                      SizedBox(
                          width: 160,
                          child: ProductCard(product: p, onTap: () {})),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ));
    Future<void> beat() async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    await beat();
    // Default: every quantity shows, the fraction unrounded.
    expect(find.text('2.5'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);

    await tester.tap(find.byKey(Key('category_stock_switch_${drinks.id}')));
    await beat();

    expect(find.text('2.5'), findsNothing);
    expect(find.text('7'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    await tester.runAsync(() async {
      final saved =
          await world.db.getSettingValue(kPosStockHiddenCategoriesKey);
      expect(decodeStockHiddenCategories(saved), {stockVisibilityKey(drinks)});
      await world.dispose();
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
