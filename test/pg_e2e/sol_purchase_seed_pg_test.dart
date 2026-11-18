@Tags(['needs_postgres'])
library;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/connection_io.dart';
import 'package:picpos_erp/core/logging/diagnostic_logger.dart';
import 'pg_world.dart';

// Inject a real SQL error only at the optional warehouse SELECT, not stock work.
class _WarehouseLookupFailure extends QueryInterceptor {
  bool armed = false;
  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (armed && statement.startsWith('SELECT * FROM "warehouses" WHERE')) {
      armed = false;
      return executor.runSelect('SELECT * FROM qa_missing_purchase_lookup', []);
    }
    return executor.runSelect(statement, args);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'DEFECT-045 failed optional branch lookup preserves purchase and outer transaction',
    () async {
      final w = await PgWorld.seed(await freshPg());
      final fault = _WarehouseLookupFailure();
      final db = AppDatabase.withExecutor(
        openPostgresConnection(safePgConfig()).interceptWith(fault),
        isPostgres: true,
      );
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();
      DiagnosticLogger.enableTestMode();
      fault.armed = true;
      late int invoiceId;
      await db.transaction(() async {
        invoiceId = await db.createPurchaseInvoice(
          supplierId: w.supplier,
          warehouseId: w.warehouse,
          paid: 0,
          items: [
            PurchaseInvoiceItemsCompanion(
              productId: Value(w.product),
              quantity: const Value(2),
              unitCost: const Value(80),
              total: const Value(160),
            ),
          ],
        );
        await db.setSetting('qa_after_purchase_lookup', 'committed');
      });
      expect(
        fault.armed,
        isFalse,
        reason: 'fault must reach the actual lookup',
      );
      final invoice = await (db.select(
        db.purchaseInvoices,
      )..where((i) => i.id.equals(invoiceId))).getSingle();
      expect(invoice.branchId, isNull);
      expect(
        DiagnosticLogger.testLog.any(
          (line) =>
              line.contains('purchase warehouse branch lookup') &&
              line.contains('42P01'),
        ),
        isTrue,
      );
      expect(await db.getSettingValue('qa_after_purchase_lookup'), 'committed');
      expect((await db.getProductById(w.product))!.currentStock, 2002);
      expect(
        (await db.getProductById(w.product))!.costPrice,
        closeTo((2000 * 60 + 160) / 2002, .001),
      );
      expect((await db.getPartyById(w.supplier))!.balance, 160);
      await w.balanced();
    },
  );

  test(
    'DEFECT-046 FK-protected seed survives while independent cleanup and outer write commit',
    () async {
      final w = await PgWorld.seed(await freshPg());
      await w.db.customStatement('''
CREATE FUNCTION qa_reject_seed_delete() RETURNS trigger LANGUAGE plpgsql AS
\$\$ BEGIN RAISE EXCEPTION 'qa seed FK failure' USING ERRCODE = '23503'; END; \$\$
''');
      await w.db.customStatement(
        'CREATE TRIGGER qa_seed_failure BEFORE DELETE ON units FOR EACH ROW EXECUTE FUNCTION qa_reject_seed_delete()',
      );
      await w.db
          .into(w.db.units)
          .insert(UnitsCompanion.insert(name: 'قطعة', symbol: 'qa'));
      await w.db
          .into(w.db.categories)
          .insert(CategoriesCompanion.insert(name: 'عام'));
      await w.db.setSetting('pos_default_warehouse_id', '${w.warehouse}');
      await w.db.setSetting('qa_keep_setting', 'kept');
      await w.db.transaction(() async {
        await w.db.wipeSeededMasterDataForClient();
        await w.db.setSetting('qa_after_seed_wipe', 'committed');
      });
      expect(
        await w.scalar("SELECT count(*) FROM units WHERE name='قطعة'"),
        greaterThan(0),
      );
      expect(
        await w.scalar("SELECT count(*) FROM categories WHERE name='عام'"),
        0,
      );
      expect(await w.db.getSettingValue('pos_default_warehouse_id'), isNull);
      expect(await w.db.getSettingValue('qa_keep_setting'), 'kept');
      expect(await w.db.getSettingValue('qa_after_seed_wipe'), 'committed');
      expect((await w.db.getProductById(w.product))!.currentStock, 2000);
      await w.db
          .into(w.db.categories)
          .insert(CategoriesCompanion.insert(name: 'عام'));
      await expectLater(
        w.db.transaction(() async {
          await w.db.wipeSeededMasterDataForClient();
          throw StateError('qa enclosing first-sync failure');
        }),
        throwsStateError,
      );
      expect(
        await w.scalar("SELECT count(*) FROM categories WHERE name='عام'"),
        1,
        reason:
            'successful optional deletes must still roll back with first-sync',
      );
    },
  );
}
