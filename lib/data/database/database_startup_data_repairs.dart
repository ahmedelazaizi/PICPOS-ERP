// Startup data-repair helpers (legacy date strings, stock-movement unit cost)
// split out of database_startup.dart (file-size ratchet). Pure extraction —
// same AppDatabase extension pattern, no behaviour change.
part of 'database.dart';

extension DatabaseStartupDataRepairs on AppDatabase {
  /// C-PERF-1 + F-DB-1: repair text-typed date columns so Drift's int cast can't
  /// crash the boot. Originally 8×6 = 48 full-table UPDATEs on EVERY boot. The
  /// maintenance made it a permanent one-shot flag, which disabled the guard
  /// forever after the first clean boot — a text date injected later (e.g. a
  /// manual backend DB edit) then re-crashed boot with no self-heal. Now: a
  /// cheap per-table detection probe runs every boot (one LIMIT-1 scan per
  /// table, ~6× cheaper than the old per-column UPDATEs), and the expensive
  /// per-column repair only fires for a table that actually holds a text date.
  /// Keeps the fast clean common case AND restores the corruption self-heal.
  /// Returns rows fixed. Table/column names are hardcoded constants (no user
  /// input) so the string-built SQL is injection-safe.
  Future<int> fixLegacyDateTimeStrings() async {
    if (_isPostgres) return -1;
    const tables = [
      'products',
      'categories',
      'parties',
      'sales_invoices',
      'purchase_invoices',
      'stock_movements',
      'table_orders',
      'users',
    ];
    const candidateCols = [
      'created_at',
      'updated_at',
      'deleted_at',
      'invoice_date',
      'order_date',
      'payment_date',
    ];
    int fixed = 0;
    for (final t in tables) {
      // Which candidate date columns actually exist on this table.
      List<String> cols;
      try {
        final info = await customSelect(
          "SELECT name FROM pragma_table_info('$t')",
        ).get();
        final present = info.map((r) => r.data['name'] as String).toSet();
        cols = candidateCols.where(present.contains).toList();
      } catch (e) {
        debugPrint('[Startup] fixDateTime pragma $t (safe-skip): $e');
        continue;
      }
      if (cols.isEmpty) continue;
      // Cheap probe: does ANY of this table's date columns hold a text value?
      final orClause = cols.map((c) => "typeof($c) = 'text'").join(' OR ');
      bool hasText;
      try {
        final hit = await customSelect(
          'SELECT 1 FROM $t WHERE $orClause LIMIT 1',
        ).get();
        hasText = hit.isNotEmpty;
      } catch (e) {
        debugPrint('[Startup] fixDateTime probe $t (safe-skip): $e');
        continue;
      }
      if (!hasText) continue; // fast path — clean table, no repair scan needed
      // Repair only the tripped table's columns.
      for (final col in cols) {
        try {
          fixed += await customUpdate(
            "UPDATE $t SET $col = CAST(strftime('%s','now') AS INTEGER) "
            "WHERE typeof($col) = 'text'",
            updates: {},
          );
        } catch (e) {
          debugPrint('[Startup] fixDateTime $t.$col (safe-skip): $e');
        }
      }
    }
    return fixed;
  }

  /// C-PERF-2: backfill historical `stock_movements.unit_cost = 0/null` from
  /// `products.cost_price`. One-shot: the WHERE only matches rows that can
  /// actually be improved (product has a positive cost), so once none remain
  /// the `startup_unit_cost_backfill_done` flag is set and later boots skip it.
  /// Returns rows fixed, or -1 when skipped.
  Future<int> backfillStockMovementUnitCost() async {
    if (_isPostgres) return -1;
    const flag = 'startup_unit_cost_backfill_done';
    if (await getSettingValue(flag) == 'true') return -1;
    int fixed = 0;
    try {
      fixed = await customUpdate(
        'UPDATE stock_movements SET unit_cost = '
        '(SELECT p.cost_price FROM products p WHERE p.id = stock_movements.product_id) '
        'WHERE (unit_cost = 0 OR unit_cost IS NULL) '
        'AND EXISTS (SELECT 1 FROM products p WHERE p.id = stock_movements.product_id '
        'AND COALESCE(p.cost_price, 0) > 0)',
        updates: {},
      );
    } catch (e) {
      debugPrint('[Startup] fixStockMovementsCost: $e');
      return 0;
    }
    // F-ACCT-2: arm the one-shot flag only once NO zero/null-cost movement
    // remains whose product still EXISTS. `fixed == 0` also occurs when the
    // remaining rows point at currently-uncosted products (cost_price = 0);
    // those gain a WAC on a later purchase and must still be backfilled, or the
    // period's COGS/inventory valuation stays understated. Orphan rows (product
    // deleted) can never be improved, so they must not pin the scan on forever.
    // Consistent with the sales-COGS backfill (F-ACCT-1). The expensive UPDATE
    // still only runs while candidates exist, preserving the C-PERF-2 win.
    int remaining = 0;
    try {
      final rows = await customSelect(
        'SELECT COUNT(*) AS c FROM stock_movements sm '
        'WHERE (sm.unit_cost = 0 OR sm.unit_cost IS NULL) '
        'AND EXISTS (SELECT 1 FROM products p WHERE p.id = sm.product_id)',
      ).get();
      remaining = (rows.first.data['c'] as int?) ?? 0;
    } catch (e) {
      debugPrint('[Startup] fixStockMovementsCost probe: $e');
      remaining = 1; // on probe failure, do NOT arm the flag — retry next boot
    }
    if (remaining == 0) await setSetting(flag, 'true');
    return fixed;
  }
}
