// DEL-1: a table that points at a product must say what that means for deleting
// it: a transaction that blocks the delete, or master data that goes with it.
// A new table (e.g. combo_items, product_channels, product_stations) fails here
// until it is added to `lib/data/database/product_deletion.dart`.
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/product_deletion.dart';
import 'package:picpos_erp/data/database/raw_tables_registry.dart';

final _productColumn = RegExp(r'(^|_)product_id$|^raw_material_id$');

void main() {
  test('every table with a product column is classified for the delete rule',
      () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final pointing = <String>{
      for (final table in db.allTables)
        if (table.$columns.any((c) => _productColumn.hasMatch(c.name)))
          table.actualTableName,
      for (final table in kRawTableRegistry)
        if (table.status == RawStatus.active &&
            table.columns.any((c) => _productColumn.hasMatch(c.name)))
          table.name,
    };
    expect(pointing.length, greaterThan(25), reason: 'the scan found too little');

    final classified = {...kProductUsageTables, ...kProductDependentTables};
    expect(pointing.difference(classified), isEmpty,
        reason: 'unclassified: add to product_deletion.dart');
    expect(kProductUsageTables.intersection(kProductDependentTables), isEmpty);

    // `products` (its own balance) and `manufacturing_orders` (through the
    // recipe) have no product column of their own.
    expect(classified.difference(pointing), {'products', 'manufacturing_orders'});
  });
}
