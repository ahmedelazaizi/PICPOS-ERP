// WHDEF — «إضافة صنف»: المخزن يُعبّأ من الإعدادات، والحفظُ قبل وصول القائمة
// ينتظرها فيُكتب الرصيدُ الافتتاحيُّ في المخزن المعبَّأ لا «بدون».
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/widgets/dialogs/add_product_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'product_tax_test_support.dart';
import 'whdef_test_support.dart';

void main() {
  testWidgets('configured warehouse: early save waits, a manual pick is kept',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    useLargeTestView(tester);
    tolerateDialogOverflow();
    final db = await bootTaxTestDb(tester);
    late int shop, other;
    late List<Warehouse> warehouses;
    await tester.runAsync(() async {
      shop = await db.insertWarehouse(
          WarehousesCompanion.insert(name: 'مخزن المحل'));
      other = await db.insertWarehouse(
          WarehousesCompanion.insert(name: 'مخزن آخر'));
      await db
          .into(db.categories)
          .insert(CategoriesCompanion.insert(name: 'فئة المخزن'));
      warehouses = await db.select(db.warehouses).get();
    });

    final list = Completer<List<Warehouse>>();
    await tester.pumpWidget(dialogHost(
      db,
      (context) => AddProductDialog.show(context),
      overrides: [
        assignableWarehousesProvider(null).overrideWith((ref) => list.future),
      ],
    ));
    await saveDefaultWarehouse(tester, shop);

    Future<void> fillAndSave(String name, {int? pick}) async {
      await tester.enterText(
          find.widgetWithText(TextField, 'اسم الصنف *'), name);
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر البيع *'), '10');
      await tester.enterText(
          find.widgetWithText(TextField, 'سعر التكلفة'), '3');
      await tester.enterText(
          find.widgetWithText(TextField, 'الرصيد الافتتاحى'), '5');
      await tester.enterText(
          find.widgetWithText(TextField, 'التصنيف *'), 'فئة المخزن');
      await settle(tester);
      await tester.tap(find.text('فئة المخزن').last);
      await settle(tester);
      if (pick != null) {
        expect(warehouseValue(tester), shop, reason: 'pre-filled');
        await tester.tap(find.byType(DropdownButton<int?>));
        await settle(tester);
        await tester.tap(find.text('مخزن آخر').last);
        await settle(tester);
        expect(warehouseValue(tester), pick);
      }
      await tester.tap(find.widgetWithText(ElevatedButton, 'حفظ'));
      await settle(tester);
    }

    Future<void> expectSavedIn(String name, int warehouseId) async {
      await tester.runAsync(() async {
        final product = await (db.select(db.products)
              ..where((p) => p.name.equals(name)))
            .getSingle();
        expect(product.warehouseId, warehouseId);
        final moves = await (db.select(db.stockMovements)
              ..where((m) => m.productId.equals(product.id)))
            .get();
        expect(moves.map((m) => m.warehouseId), [warehouseId]);
      });
    }

    await tester.tap(find.text('open'));
    await settle(tester);
    await fillAndSave('صنف مبكر');
    expect(find.byType(AddProductDialog), findsOneWidget,
        reason: 'still waiting for the warehouse list');

    list.complete(warehouses);
    await settle(tester, until: () => !dialogOpen<AddProductDialog>());
    await expectSavedIn('صنف مبكر', shop);

    await tester.tap(find.text('open'));
    await settle(tester);
    await fillAndSave('صنف مغيّر', pick: other);
    await settle(tester, until: () => !dialogOpen<AddProductDialog>());
    await expectSavedIn('صنف مغيّر', other);

    await finish(tester);
  });
}
