// قرار الاحتفاظ 16-12-2026: الصيانة لا تمحو المال أو أثر التدقيق.
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';

void main() {
  test('الصيانة تحفظ صفوف الخزينة والمخزون والتدقيق القديمة والحديثة', () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);
    final safe = await db.into(db.safes).insert(SafesCompanion.insert(name: 'خزينة'));
    final warehouse = await db.into(db.warehouses).insert(WarehousesCompanion.insert(name: 'مخزن'));
    final product = await db.into(db.products).insert(ProductsCompanion.insert(code: 'RET-1', name: 'صنف'));
    final dates = [DateTime.now().subtract(const Duration(days: 1900)), DateTime.now()];
    for (var i = 0; i < dates.length; i++) {
      await db.into(db.safeTransactions).insert(SafeTransactionsCompanion.insert(
        safeId: safe, transactionType: 'receipt', voucherNumber: 'RET-$i',
        amount: 1, balanceAfter: 1, category: 'sales', createdAt: Value(dates[i]),
      ));
      await db.into(db.stockMovements).insert(StockMovementsCompanion.insert(
        productId: product, warehouseId: warehouse, movementType: 'adjustment',
        quantity: 1, balanceAfter: 1, createdAt: Value(dates[i]),
      ));
      await db.into(db.activityLogs).insert(ActivityLogsCompanion.insert(
        userName: 'اختبار', action: 'edit', entityType: 'invoice',
        description: 'أثر تدقيق', createdAt: Value(dates[i]),
      ));
    }
    final beforeSafe = await db.select(db.safeTransactions).get();
    final beforeStock = await db.select(db.stockMovements).get();
    final beforeLogs = await db.select(db.activityLogs).get();
    expect(beforeSafe.length, greaterThanOrEqualTo(2));
    expect(beforeStock.length, greaterThanOrEqualTo(2));
    expect(beforeLogs.length, greaterThanOrEqualTo(2));

    final result = await db.runFullMaintenance();

    expect(await db.select(db.safeTransactions).get(), beforeSafe);
    expect(await db.select(db.stockMovements).get(), beforeStock);
    expect(await db.select(db.activityLogs).get(), beforeLogs);
    expect(result.keys, unorderedEquals(['integrityOk', 'dbSizeBytes']));
    expect(result['integrityOk'], isTrue);
  });
}
