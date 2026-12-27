// WHDEF — الإضافةُ السريعة (ماسح البيع) تربط الصنفَ بمخزن الإعدادات بلا سؤال.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/presentation/pos/dialogs/quick_add_product_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'product_tax_test_support.dart';
import 'whdef_test_support.dart';

void main() {
  testWidgets('quick add stores the configured warehouse', (tester) async {
    SharedPreferences.setMockInitialValues({});
    useLargeTestView(tester);
    tolerateDialogOverflow();
    final db = await bootTaxTestDb(tester);
    late int shop;
    await tester.runAsync(() async {
      shop = await db.insertWarehouse(
          WarehousesCompanion.insert(name: 'مخزن المحل'));
    });

    await tester.pumpWidget(dialogHost(
        db, (context) => QuickAddProductDialog.show(context, '6291000')));
    await saveDefaultWarehouse(tester, shop);
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'اسم الصنف *'), 'صنف سريع');
    await tester.enterText(find.widgetWithText(TextField, 'سعر البيع *'), '4');
    await tester.tap(find.text('حفظ وإضافة للسلة'));
    await settle(tester, until: () => !dialogOpen<QuickAddProductDialog>());

    await tester.runAsync(() async {
      final product = await (db.select(db.products)
            ..where((p) => p.name.equals('صنف سريع')))
          .getSingle();
      expect(product.warehouseId, shop);
    });
    await finish(tester);
  });
}
