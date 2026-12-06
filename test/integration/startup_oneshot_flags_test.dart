// Group C — startup performance. The stock_movements.unit_cost and sales COGS
// backfills gate behind one-shot settings flags: once no improvable row remains
// the flag is set and later boots skip the scan (returns -1 when short-circuited).
//
// fixLegacyDateTimeStrings is NOT one-shot (F-DB-1): a permanent flag would
// disable the corruption guard forever after the first clean boot, so a text
// date injected later (manual DB edit) would re-crash boot. It runs a cheap
// per-table probe every boot and repairs only tables that actually hold a text
// date — keeping the fast clean path AND the self-heal.

import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/extensions/sales_cogs_backfill_extension.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting());
  tearDown(() async => db.close());

  test('C-PERF-1/F-DB-1 fixLegacyDateTimeStrings probes every boot (no permanent skip)',
      () async {
    expect(await db.fixLegacyDateTimeStrings(), 0,
        reason: 'clean DB: cheap probe finds no text-typed dates to fix');
    // Must NOT arm a permanent one-shot flag: the corruption guard has to keep
    // running so a text date injected on a LATER boot still self-heals instead
    // of crashing Drift's int cast at boot.
    expect(await db.fixLegacyDateTimeStrings(), 0,
        reason: 'still probes on the next boot — no one-shot disable');
    expect(await db.getSettingValue('startup_fix_datetime_done'), isNull,
        reason: 'F-DB-1: the permanent skip flag must no longer be set');
  });

  // DEFECT-225 / DEFECT-226: the boot no longer raises historical costs to the
  // current product cost. The two repair methods stay as manual tools only;
  // the two tests below keep their flag mechanics on a clean DB, and the
  // tests after them pin that the boot path does not call them.
  test('C-PERF-2 (manual tool) backfillStockMovementUnitCost flag mechanics '
      'on a clean DB', () async {
    await db.setSetting('startup_unit_cost_backfill_done', 'no');
    expect(await db.backfillStockMovementUnitCost(), 0);
    expect(await db.getSettingValue('startup_unit_cost_backfill_done'), 'true');
    expect(await db.backfillStockMovementUnitCost(), -1);
  });

  test('C-PERF-3 (manual tool) backfillSalesItemCostPriceOnce flag mechanics '
      'on a clean DB', () async {
    await db.setSetting('cogs_backfill_done', 'no');
    expect(await db.backfillSalesItemCostPriceOnce(), 0);
    expect(await db.getSettingValue('cogs_backfill_done'), 'true');
    expect(await db.backfillSalesItemCostPriceOnce(), -1);
  });

  test('DEFECT-225 boot leaves a zero unit_cost movement at 0 and does not '
      'raise the one-shot flag', () async {
    final wh = (await db.getDefaultWarehouse())!;
    final productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'BOOT-ZC',
      name: 'منتج بتكلفة حالية',
      costPrice: const Value(7.5),
      trackInventory: const Value(true),
    ));
    final movementId = await db.into(db.stockMovements).insert(
          StockMovementsCompanion.insert(
            productId: productId,
            warehouseId: wh.id,
            movementType: 'sale',
            quantity: -2,
            unitCost: const Value(0),
            balanceAfter: 0,
          ),
        );
    await db.setSetting('startup_unit_cost_backfill_done', 'no');

    // The same entry point the real open runs (Phase 5 -> startup patches).
    await db.runBeforeOpen(const OpeningDetails(1, 1));

    final row = await (db.select(db.stockMovements)
          ..where((m) => m.id.equals(movementId)))
        .getSingle();
    expect(row.unitCost, 0,
        reason: 'boot must not rewrite history with the current cost');
    expect(await db.getSettingValue('startup_unit_cost_backfill_done'),
        isNot('true'),
        reason: 'boot must not arm the repair flag');
    expect(await db.getSettingValue('cogs_backfill_done'), isNot('true'));
  });

  test('regression: the rest of the boot path still self-heals account '
      'purposes', () async {
    const purpose = 'loyalty_breakage_revenue';
    await (db.delete(db.accountMappings)
          ..where((m) => m.purpose.equals(purpose)))
        .go();
    expect(
        await (db.select(db.accountMappings)
              ..where((m) => m.purpose.equals(purpose)))
            .get(),
        isEmpty);

    await db.runBeforeOpen(const OpeningDetails(1, 1));

    expect(
        await (db.select(db.accountMappings)
              ..where((m) => m.purpose.equals(purpose)))
            .get(),
        isNotEmpty,
        reason: 'startup account-purpose repair must keep working');
  });

  test('DEFECT-226 boot sources no longer call the sales-item cost repair',
      () {
    final main = File('lib/main.dart').readAsStringSync();
    final startup = File('lib/data/database/database_startup.dart')
        .readAsStringSync();
    final call = RegExp(
        r'(backfillSalesItemCostPrice(Once)?|backfillStockMovementUnitCost)\(\)');
    expect(call.hasMatch(main.replaceAll(RegExp(r'//[^\n]*'), '')), isFalse,
        reason: 'lib/main.dart must not invoke the cost repairs');
    expect(call.hasMatch(startup.replaceAll(RegExp(r'//[^\n]*'), '')), isFalse,
        reason: 'database_startup.dart must not invoke the cost repairs');
  });

  test('DEFECT-226 boot leaves a zero sales-item cost snapshot untouched',
      () async {
    final wh = (await db.getDefaultWarehouse())!;
    final productId = await db.insertProduct(ProductsCompanion.insert(
      code: 'BOOT-SI',
      name: 'منتج بتكلفة حالية',
      costPrice: const Value(9.0),
      trackInventory: const Value(true),
    ));
    final roleId = await db
        .into(db.roles)
        .insert(RolesCompanion.insert(name: 'boot-role'));
    final userId = await db.createUser(
      username: 'boot-user',
      password: 'pw',
      displayName: 'Boot',
      roleId: roleId,
    );
    final invId = await db.into(db.salesInvoices).insert(
          SalesInvoicesCompanion.insert(
            invoiceNumber: 'BOOT-SI-1',
            warehouseId: wh.id,
            userId: userId,
            invoiceDate: DateTime(2026, 1, 1),
            subtotal: const Value(10),
            total: const Value(10),
          ),
        );
    final itemId = await db.into(db.salesInvoiceItems).insert(
          SalesInvoiceItemsCompanion.insert(
            invoiceId: invId,
            productId: productId,
            quantity: 1,
            unitPrice: 10,
            total: 10,
            costPrice: const Value(0),
          ),
        );
    await db.setSetting('cogs_backfill_done', 'no');

    await db.runBeforeOpen(const OpeningDetails(1, 1));

    final item = await (db.select(db.salesInvoiceItems)
          ..where((i) => i.id.equals(itemId)))
        .getSingle();
    expect(item.costPrice, 0);
    expect(await db.getSettingValue('cogs_backfill_done'), isNot('true'));
  });
}
