// ACC-1: the average cost is exact (3 pieces at 10.000 cost 3.33333… each) and
// the dialog shows 3.333. Saving a new name must not write 3.333 over it: the
// stock would be worth 9.999 against 10.000 in the ledger.
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/providers/providers.dart';
import 'package:picpos_erp/domain/entities/product_entity.dart';
import 'package:picpos_erp/presentation/screens/products/widgets/product_edit_dialog.dart';

import 'product_tax_test_support.dart';

void main() {
  testWidgets('renaming a product keeps its exact cost',
      (tester) async {
    useLargeTestView(tester);
    tolerateDialogOverflow();
    final db = await bootTaxTestDb(tester);
    late int id;
    await tester.runAsync(() async {
      id = await db.into(db.products).insert(ProductsCompanion.insert(
            code: 'KC1',
            name: 'P-KC1',
            costPrice: const Value(10 / 3),
            salePrice: const Value(5),
          ));
    });

    Future<Product> rename(String from, String to) async {
      final stored =
          (await tester.runAsync(() => db.getProductById(id)))!;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(taxTestHost(
        ProductEditDialog(
          key: UniqueKey(),
          product: ProductEntity(
            id: id,
            code: stored.code,
            name: stored.name,
            salePrice: stored.salePrice,
            costPrice: stored.costPrice,
            currentStock: 0,
            minStock: 0,
            taxRate: 0,
          ),
        ),
        db: db,
      ));
      Future<void> settle() async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await settle();
      await tester.enterText(
          find.widgetWithText(TextField, from).first, to);
      await tester.tap(find.text('حفظ'));
      await settle();
      return (await tester.runAsync(() => db.getProductById(id)))!;
    }

    final renamed = await rename('P-KC1', 'P-KC2');
    expect(renamed.name, 'P-KC2');
    expect(renamed.costPrice, 10 / 3);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}