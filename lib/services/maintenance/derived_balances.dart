// Balances that are stored beside the ledgers they come from. A purge reads the
// effect of the rows it is about to delete ([LedgerEffect.of]), deletes them,
// then takes exactly that effect out ([LedgerEffect.takeOut]): a balance that
// never had a movement row (an old import) keeps its own part.
import 'package:drift/drift.dart';

import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import 'maintenance_tx.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(Object? v) => (v! as num).toInt();

/// Quantities carry more digits than money; this only removes float noise.
double _qty(double v) => (v * 1e6).roundToDouble() / 1e6;

const String _signedSafeAmount =
    "CASE WHEN transaction_type IN ('receipt', 'deposit') THEN amount "
    "WHEN transaction_type IN ('payment', 'withdrawal') THEN -amount ELSE 0 END";

typedef StockKey = (int product, int warehouse);

class LedgerEffect {
  LedgerEffect._(this.stock, this.stockByBatch, this.safes, this.accounts);

  /// Signed quantity per item and warehouse.
  final Map<StockKey, double> stock;

  /// The same quantity split by lot; the key `null` is what no lot recorded.
  final Map<StockKey, Map<int?, double>> stockByBatch;
  final Map<int, double> safes;

  /// Debit minus credit per account, posted entries only.
  final Map<int, double> accounts;

  static Future<LedgerEffect> of(
    MaintenanceTx tx, {
    required String movements,
    required String safeRows,
    required Set<int> journals,
  }) async {
    final batch = await tx.hasColumn('stock_movements', 'batch_id')
        ? 'batch_id'
        : 'NULL';
    final stock = <StockKey, double>{};
    final byBatch = <StockKey, Map<int?, double>>{};
    for (final r in await tx.select(
        'SELECT product_id, warehouse_id, $batch AS lot, SUM(quantity) AS q '
        'FROM stock_movements WHERE ($movements) AND deleted_at IS NULL '
        'GROUP BY 1, 2, 3')) {
      final key = (_int(r['product_id']), _int(r['warehouse_id']));
      final q = _num(r['q']);
      stock[key] = (stock[key] ?? 0) + q;
      (byBatch[key] ??= {})[(r['lot'] as num?)?.toInt()] = q;
    }
    final safes = {
      for (final r in await tx.select(
          'SELECT safe_id, SUM($_signedSafeAmount) AS v FROM safe_transactions '
          'WHERE ($safeRows) AND deleted_at IS NULL GROUP BY safe_id'))
        _int(r['safe_id']): _num(r['v']),
    };
    final accounts = <int, double>{};
    for (final list in MaintenanceTx.lists(journals)) {
      for (final r in await tx.select(
          'SELECT l.account_id AS id, SUM(l.debit - l.credit) AS v '
          'FROM journal_entry_lines l '
          'JOIN journal_entries e ON e.id = l.entry_id '
          'WHERE e.id IN ($list) AND e.is_posted AND NOT e.is_deleted '
          'GROUP BY l.account_id')) {
        final id = _int(r['id']);
        accounts[id] = (accounts[id] ?? 0) + _num(r['v']);
      }
    }
    return LedgerEffect._(stock, byBatch, safes, accounts);
  }

  Future<void> takeOut(MaintenanceTx tx, {required String reason}) async {
    await _takeOutStock(tx);
    await _repriceItems(tx, {for (final k in stock.keys) k.$1});
    await _takeOutSafes(tx);
    await _takeOutParties(tx, reason);
  }

  Future<void> _takeOutStock(MaintenanceTx tx) async {
    final db = tx.db;
    for (final MapEntry(key: (product, warehouse), value: q) in stock.entries) {
      final row = await (db.select(db.inventoryBalances)
            ..where((b) =>
                b.productId.equals(product) & b.warehouseId.equals(warehouse)))
          .getSingleOrNull();
      final left = _qty((row?.quantity ?? 0) - q);
      if (row == null) {
        if (left == 0) continue;
        await db.into(db.inventoryBalances).insert(
            InventoryBalancesCompanion.insert(
                productId: product,
                warehouseId: warehouse,
                quantity: Value(left)));
      } else {
        await (db.update(db.inventoryBalances)
              ..where((b) => b.id.equals(row.id)))
            .write(InventoryBalancesCompanion(
                quantity: Value(left), lastUpdated: Value(DateTime.now())));
      }
      await _takeOutBatches(tx, product, warehouse, left);
      if (tx.has('location_stock') &&
          await tx.count('location_stock',
                  'product_id = $product AND warehouse_id = $warehouse') >
              0) {
        await db.syncDefaultBinStock(product, warehouse);
      }
    }
    final products = {for (final k in stock.keys) k.$1};
    for (final list in MaintenanceTx.lists(products)) {
      await tx.update(
          'products',
          'current_stock = (SELECT COALESCE(SUM(b.quantity), 0) '
              'FROM inventory_balances b WHERE b.product_id = products.id)',
          'id IN ($list)');
      await _refreshRunningStock(db, list);
    }
  }

  /// What a sale took from a lot goes back to it. A sale that spread over
  /// several lots did not record them: its quantity returns to the oldest lots
  /// that still have room. The lots never hold more than the warehouse does.
  Future<void> _takeOutBatches(
      MaintenanceTx tx, int product, int warehouse, double onHand) async {
    final db = tx.db;
    final lots = await (db.select(db.productBatches)
          ..where((b) =>
              b.productId.equals(product) & b.warehouseId.equals(warehouse))
          ..orderBy([(b) => OrderingTerm.asc(b.createdAt), (b) => OrderingTerm.asc(b.id)]))
        .get();
    if (lots.isEmpty) return;
    final effect = {...?stockByBatch[(product, warehouse)]};
    final quantity = {for (final l in lots) l.id: l.quantity};
    var unassigned = -(effect.remove(null) ?? 0);
    for (final e in effect.entries) {
      if (quantity.containsKey(e.key)) {
        quantity[e.key!] = quantity[e.key]! - e.value;
      } else {
        unassigned -= e.value;
      }
    }
    for (final l in lots) {
      if (unassigned <= 0) break;
      final room = l.initialQuantity - quantity[l.id]!;
      if (room <= 0) continue;
      final back = room < unassigned ? room : unassigned;
      quantity[l.id] = quantity[l.id]! + back;
      unassigned -= back;
    }
    var excess = quantity.values.fold<double>(0, (a, b) => a + (b > 0 ? b : 0)) -
        (onHand > 0 ? onHand : 0);
    for (final l in lots) {
      // A lot never ends above what it was received with (0 once its purchase
      // is deleted), unless it already stood above it.
      final cap = l.initialQuantity > l.quantity ? l.initialQuantity : l.quantity;
      var q = quantity[l.id]!.clamp(0, cap).toDouble();
      if (excess > 0 && q > 0) {
        final take = excess < q ? excess : q;
        q -= take;
        excess -= take;
      }
      q = _qty(q);
      if (q == l.quantity) continue;
      await (db.update(db.productBatches)..where((b) => b.id.equals(l.id)))
          .write(ProductBatchesCompanion(
              quantity: Value(q),
              status: Value(q > 0
                  ? (l.status == 'depleted' ? 'active' : l.status)
                  : 'depleted')));
    }
  }

  /// `balance_after` of the movements that stay, counted back from the balance.
  static Future<void> _refreshRunningStock(AppDatabase db, String products) =>
      db.customUpdate(
        'UPDATE stock_movements SET balance_after = r.bal FROM ('
        'SELECT m.id AS mid, COALESCE(b.quantity, 0) '
        '- SUM(m.quantity) OVER (PARTITION BY m.product_id, m.warehouse_id) '
        '+ SUM(m.quantity) OVER (PARTITION BY m.product_id, m.warehouse_id '
        'ORDER BY m.id) AS bal '
        'FROM stock_movements m LEFT JOIN inventory_balances b '
        'ON b.product_id = m.product_id AND b.warehouse_id = m.warehouse_id '
        'WHERE m.deleted_at IS NULL AND m.product_id IN ($products)) AS r '
        'WHERE r.mid = stock_movements.id',
        updates: {db.stockMovements},
      );

  /// Average cost = value still in the stock ledger / quantity on hand, the
  /// rule of `recalculateProductWAC`, here also for an item left with opening
  /// stock only. An item whose ledger cannot answer (nothing on hand, a
  /// movement without a cost, stock that has no movements) keeps its cost.
  static Future<void> _repriceItems(MaintenanceTx tx, Set<int> products) async {
    final db = tx.db;
    for (final list in MaintenanceTx.lists(products)) {
      final landed = <int, double>{
        if (tx.has('landed_cost_allocations'))
          for (final r in await tx.select(
              'SELECT pii.product_id AS id, SUM(a.allocated_amount) AS v '
              'FROM landed_cost_allocations a '
              'JOIN landed_cost_sheets s ON s.id = a.sheet_id '
              'JOIN purchase_invoice_items pii ON pii.id = a.purchase_item_id '
              'JOIN purchase_invoices p ON p.id = pii.invoice_id '
              "WHERE s.status = 'applied' AND p.status <> 'voided' "
              'AND NOT p.is_deleted AND pii.product_id IN ($list) '
              'GROUP BY pii.product_id'))
            _int(r['id']): _num(r['v']),
      };
      final rows = await tx.select(
          'SELECT p.id, p.cost_price, p.current_stock, '
          'SUM(m.quantity) AS q, SUM(m.quantity * m.unit_cost) AS v, '
          'SUM(CASE WHEN m.quantity <> 0 AND m.unit_cost = 0 '
          "AND m.movement_type NOT IN ('transfer_in', 'transfer_out') "
          'THEN 1 ELSE 0 END) AS uncosted '
          'FROM products p JOIN stock_movements m ON m.product_id = p.id '
          'AND m.deleted_at IS NULL WHERE p.id IN ($list) '
          'GROUP BY p.id, p.cost_price, p.current_stock');
      for (final r in rows) {
        final id = _int(r['id']);
        final onHand = _num(r['current_stock']);
        final value = _num(r['v']) + (landed[id] ?? 0);
        if (onHand <= 0 || value <= 0 || _num(r['uncosted']) > 0) continue;
        if ((_num(r['q']) - onHand).abs() > 0.0005) continue;
        final cost = value / onHand;
        if ((cost - _num(r['cost_price'])).abs() < 0.0005) continue;
        await (db.update(db.products)..where((p) => p.id.equals(id))).write(
            ProductsCompanion(
                costPrice: Value(cost), updatedAt: Value(DateTime.now())));
        await (db.update(db.inventoryBalances)
              ..where((b) => b.productId.equals(id)))
            .write(InventoryBalancesCompanion(averageCost: Value(cost)));
      }
    }
  }

  Future<void> _takeOutSafes(MaintenanceTx tx) async {
    final db = tx.db;
    for (final MapEntry(key: id, value: v) in safes.entries) {
      final safe = await (db.select(db.safes)..where((s) => s.id.equals(id)))
          .getSingle();
      await (db.update(db.safes)..where((s) => s.id.equals(id))).write(
          SafesCompanion(balance: Value(FinancialUtils.round(safe.balance - v))));
    }
    if (safes.isEmpty) return;
    await db.customUpdate(
      'UPDATE safe_transactions SET balance_after = r.bal FROM ('
      'SELECT t.id AS tid, s.balance '
      '- SUM($_signedSafeAmount) OVER (PARTITION BY t.safe_id) '
      '+ SUM($_signedSafeAmount) OVER (PARTITION BY t.safe_id ORDER BY t.id) '
      'AS bal FROM safe_transactions t JOIN safes s ON s.id = t.safe_id '
      'WHERE t.deleted_at IS NULL AND t.safe_id IN (${safes.keys.join(',')})'
      ') AS r WHERE r.tid = safe_transactions.id',
      updates: {db.safeTransactions},
    );
  }

  Future<void> _takeOutParties(MaintenanceTx tx, String reason) async {
    final db = tx.db;
    for (final list in MaintenanceTx.lists(accounts.keys)) {
      for (final r in await tx.select(
          'SELECT id, account_id, balance, is_customer, is_supplier '
          'FROM parties WHERE account_id IN ($list)')) {
        final supplierOnly =
            _isTrue(r['is_supplier']) && !_isTrue(r['is_customer']);
        final effect =
            accounts[_int(r['account_id'])]! * (supplierOnly ? -1 : 1);
        final before = _num(r['balance']);
        final change = FinancialUtils.round(before - effect) - before;
        if (change.abs() < 0.0005) continue;
        await db.adjustPartyBalance(_int(r['id']), change,
            changeReason: reason);
      }
    }
  }

  static bool _isTrue(Object? v) => v == true || v == 1;
}
