// The two operations that erase no document: deleting items and categories
// nothing uses, and bringing stock to zero through a count.
import 'package:drift/drift.dart';

import '../../core/i18n/tr.dart';
import '../../data/database/database.dart';
import '../../data/database/product_deletion.dart';
import '../../data/database/stock_audit_warehouse.dart';
import 'maintenance_tx.dart';

/// Deletes every item nothing ever used, by the application's own rule
/// ([ProductDeletionDao.deleteUnusedProduct]), then every category left with no
/// item and no sub-category. Protected and locked categories stay.
Future<void> deleteUnusedCatalog(MaintenanceTx tx) async {
  final db = tx.db;
  var items = 0;
  for (final id in await tx.ids('products', 'deleted_at IS NULL')) {
    try {
      await db.deleteUnusedProduct(id);
      items++;
    } on ProductInUseException {
      continue;
    }
  }
  if (items > 0) tx.counts['products'] = items;

  // A parent becomes empty once its last sub-category is gone.
  var categories = 0;
  for (var removed = 1; removed > 0; categories += removed) {
    removed = 0;
    final empty = await tx.ids(
        'categories',
        'deleted_at IS NULL '
            'AND NOT EXISTS (SELECT 1 FROM products p '
            'WHERE p.category_id = categories.id AND p.deleted_at IS NULL) '
            'AND NOT EXISTS (SELECT 1 FROM categories c '
            'WHERE c.parent_id = categories.id AND c.deleted_at IS NULL)');
    for (final id in empty) {
      try {
        await db.deleteCategory(id);
        removed++;
      } on CategoryDeleteBlockedException {
        continue;
      }
    }
  }
  if (categories > 0) tx.counts['categories'] = categories;
}

/// Counts every item at zero, one stock count per warehouse, posted by the
/// application's own settlement ([AppDatabase.finalizeAudit]): movements are
/// added, none is deleted, and the difference is a journal entry.
Future<void> zeroStockByCount(MaintenanceTx tx, {required int? userId}) async {
  final db = tx.db;
  if (await tx.count('stock_audits', "status = 'open'") > 0) {
    // Settling an old count later would bring its quantities back.
    throw StateError(tr('يوجد جرد مفتوح. أكمله أو ألغه من شاشة الجرد ثم أعد المحاولة.'));
  }
  var items = 0;
  var documents = 0;
  final journalsBefore = await tx.count('journal_entries');
  for (final warehouse in await db.select(db.warehouses).get()) {
    final rows = await (db.select(db.inventoryBalances)
          ..where((b) =>
              b.warehouseId.equals(warehouse.id) & b.quantity.equals(0).not()))
        .get();
    if (rows.isEmpty) continue;
    final audit = await db.createStockAuditForWarehouse(
      warehouseId: warehouse.id,
      userId: userId,
      notes: tr('أداة الصيانة: تصفير المخزون'),
      enforceScope: false,
    );
    for (final b in rows) {
      await db.saveAuditItem(
        auditId: audit,
        productId: b.productId,
        expectedQuantity: b.quantity,
        actualQuantity: 0,
      );
    }
    await db.finalizeAudit(audit);
    for (final b in rows) {
      // The count settles the warehouse balance; its lots and bins follow.
      if (b.quantity > 0) {
        await db.shrinkBatchesForLoss(
          productId: b.productId,
          warehouseId: b.warehouseId,
          quantity: b.quantity,
        );
      }
      if (tx.has('location_stock')) {
        await tx.update('location_stock', 'quantity = 0',
            'product_id = ${b.productId} AND warehouse_id = ${b.warehouseId}');
      }
    }
    documents++;
    items += rows.length;
  }
  if (documents == 0) return;
  tx.counts['stock_audits'] = documents;
  tx.counts['inventory_balances'] = items;
  final journals = await tx.count('journal_entries') - journalsBefore;
  if (journals > 0) tx.counts['journal_entries'] = journals;
}
