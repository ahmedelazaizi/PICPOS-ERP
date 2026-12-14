// م-ح-47 (ب) / ج2-02 — تعبئة `inventory_balances` المفقودة عند الإقلاع لا تتخطى
// قيدها بصمت.
//
// كانت الدالة تُنشئ صفّ الرصيد وحركة `opening_stock` ثم تُحاول القيد داخل
// `try/catch` يبتلع الفشل (أو يتخطّى عند غياب حساب المخزون/«الأرصدة الافتتاحية»)،
// فيبقى رصيدٌ مخزني بلا قيد (ذكرها تقرير ج2-أ كمسار لم يُعالَج).
//
// الآن: كل صنف في معاملة مستقلة تضم الرصيد والحركة وقيدهما؛ إن غاب حسابٌ أو
// فشل القيد تتراجع هذه المعاملة كلها (لا رصيد بلا قيد) ويُسجَّل خطأ ظاهر في سجل
// التشخيص باسم الصنف والسبب، ويكمل الإقلاع بباقي الأصناف (لا يُكسَر الإقلاع)،
// ويُعاد المحاولة في الإقلاع التالي (الدالة idempotent).
import 'package:drift/drift.dart';

import '../../core/logging/diagnostic_logger.dart';
import '../../domain/entities/accounting_entities.dart' show JournalLine;
import 'database.dart';
import 'opening_stock_posting.dart';

extension InventoryBalanceBackfill on AppDatabase {
  /// يعيد عدد الأصناف التي أُنشئ رصيدها (مع قيدها حين لها قيمة).
  Future<int> backfillInventoryBalances() async {
    // م5: لا حركة opening_stock في فترة مقفلة — تُؤجَّل لإقلاعٍ لاحق (idempotent).
    if (await closedPeriodLabelFor(DateTime.now()) != null) return 0;
    final orphans = await customSelect(
      '''
      SELECT p.id AS product_id,
             p.warehouse_id AS warehouse_id,
             p.current_stock AS current_stock,
             p.cost_price AS cost_price,
             p.name AS product_name
      FROM products p
      WHERE p.current_stock > 0
        AND p.warehouse_id IS NOT NULL
        AND NOT EXISTS (
          SELECT 1 FROM inventory_balances ib
          WHERE ib.product_id = p.id AND ib.warehouse_id = p.warehouse_id
        )
      ''',
      readsFrom: {products, inventoryBalances},
    ).get();
    if (orphans.isEmpty) return 0;

    var created = 0;
    for (final row in orphans) {
      final productId = row.read<int>('product_id');
      final warehouseId = row.read<int>('warehouse_id');
      final quantity = row.read<double>('current_stock');
      final cost = row.read<double>('cost_price');
      final productName = row.read<String>('product_name');
      try {
        await transaction(() async {
          await into(inventoryBalances).insert(
            InventoryBalancesCompanion.insert(
              productId: productId,
              warehouseId: warehouseId,
              quantity: Value(quantity),
              averageCost: Value(cost),
            ),
          );
          await createStockMovement(
            StockMovementsCompanion.insert(
              productId: productId,
              warehouseId: warehouseId,
              movementType: 'opening_stock',
              quantity: quantity,
              balanceAfter: quantity,
              unitCost: Value(cost),
              notes: const Value('Backfill: materialise missing inventory_balances'),
            ),
          );
          final openingValue = quantity * cost;
          if (openingValue <= 0) return; // بلا قيمة ⇒ لا قيد مطلوب
          final invAcc = await inventoryAccountForProductId(productId);
          final equityAcc = await accountingDao.getAccountByPurpose('opening_equity');
          if (invAcc == null || equityAcc == null) {
            throw OpeningStockPostingException(
              'تعذّر تسجيل الرصيد الافتتاحي للصنف "$productName": '
              '${invAcc == null ? 'حساب المخزون غير مربوط' : 'حساب «الأرصدة الافتتاحية» غير مربوط'}'
              '. اربط الحساب من إعدادات الحسابات (لا يُحفظ رصيد مخزون بلا قيد).',
            );
          }
          await createJournalEntry(
            description: 'رصيد مخزون افتتاحي — $productName',
            date: DateTime.now(),
            lines: [
              JournalLine(
                accountId: invAcc.id,
                debit: openingValue,
                description: 'مخزون افتتاحي — $productName',
              ),
              JournalLine(
                accountId: equityAcc.id,
                credit: openingValue,
                description: 'رصيد افتتاحي محوّل للمخزون — $productName',
              ),
            ],
            referenceType: 'opening_inventory',
            referenceId: productId,
            isAutoPosted: true,
          );
        });
        created++;
      } catch (e, st) {
        await DiagnosticLogger.logError(
          'BACKFILL-OPENING',
          'inventory_balances backfill skipped for "$productName" '
              '(product=$productId, warehouse=$warehouseId, qty=$quantity): '
              'balance, movement and entry rolled back together; retried next start',
          e,
          st,
        );
      }
    }
    return created;
  }
}