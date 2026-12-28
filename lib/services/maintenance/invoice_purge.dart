// Deletes ALL sales invoices, or ALL purchase invoices, with their returns and
// exactly the rows posted for them. Vouchers, expenses, opening balances, the
// other kind of invoice and everything posted for it are not touched.
//
// There is no date range here and no renumbering, on purpose.
import '../../domain/models/loyalty_points_rules.dart'
    show kLoyaltyNonBalanceTypes;
import 'derived_balances.dart';
import 'maintenance_tx.dart';

/// What a kind of invoice writes, by the reference names its writers use.
class InvoiceFamily {
  const InvoiceFamily._({
    required this.table,
    required this.allocationType,
    required this.safeTypes,
    required this.journalTypes,
    required this.movementTypes,
    required this.unreferencedMovement,
    required this.draftKind,
    required this.reason,
  });

  final String table;
  final String allocationType;

  /// `safe_transactions.reference_type`: money taken or refunded on the
  /// invoice itself. A voucher later allocated to it is not one of these.
  final Set<String> safeTypes;

  /// `journal_entries.reference_type` used by this family alone.
  final Set<String> journalTypes;

  /// `stock_movements.reference_type`.
  final Set<String> movementTypes;

  /// Old rows carry a movement type and no reference.
  final String unreferencedMovement;
  final String draftKind;
  final String reason;

  static const sales = InvoiceFamily._(
    table: 'sales_invoices',
    allocationType: 'sales',
    safeTypes: {
      'sales_invoice', 'sale_invoice', 'sale', 'cash_sale', 'credit_sale',
      'sales_invoice_void', 'sales_return', 'sales_return_reverse',
      'sales_return_damaged', 'return_cancel', 'sales_return_payout',
    },
    journalTypes: {
      'sale', 'cash_sale', 'credit_sale', 'sales_invoice', 'sale_invoice',
      'deferred_sale', 'deferred_sale_reversal', 'sales_invoice_void',
      'sales_invoice_payment_correction', 'sales_return',
      'sales_return_damaged', 'return_cancel', 'sales_return_payout',
      'loyalty_earn', 'loyalty_earn_reversal',
      // Correct the cost of goods SOLD before they were bought: without the
      // sale there is nothing to correct.
      'negative_stock_cost_adjustment', 'negative_stock_cost_adjustment_void',
    },
    movementTypes: {
      'sales_invoice', 'sale_invoice', 'sale', 'sales_return',
      'sales_return_damaged', 'return_cancel',
    },
    unreferencedMovement: 'sale',
    draftKind: 'sales',
    reason: 'أداة الصيانة: حذف فواتير البيع',
  );

  static const purchases = InvoiceFamily._(
    table: 'purchase_invoices',
    allocationType: 'purchase',
    safeTypes: {
      'purchase_invoice', 'purchase', 'purchase_invoice_void',
      'purchase_return', 'purchase_return_reverse',
    },
    journalTypes: {
      'purchase_invoice', 'purchase', 'purchase_invoice_void',
      'purchase_return', 'purchase_return_reverse', 'landed_cost',
      'landed_cost_void', 'negative_stock_cost_adjustment',
      'negative_stock_cost_adjustment_void',
    },
    movementTypes: {
      'purchase_invoice', 'purchase', 'purchase_return',
      'purchase_return_reverse',
    },
    unreferencedMovement: 'purchase',
    draftKind: 'purchase',
    reason: 'أداة الصيانة: حذف فواتير المشتريات',
  );
}

String _in(Iterable<String> values) => values.map((v) => "'$v'").join(', ');

Future<void> purgeInvoices(MaintenanceTx tx, InvoiceFamily family) async {
  final sales = family.table == 'sales_invoices';
  final safeRows = 'reference_type IN (${_in(family.safeTypes)})';
  final movements = 'reference_type IN (${_in(family.movementTypes)}) '
      'OR (reference_type IS NULL '
      "AND movement_type = '${family.unreferencedMovement}')";

  // Everything is identified before the first delete: several entries are
  // reachable only through a row that is about to go.
  final journals = await _journalsOf(tx, family, safeRows);
  final effect = await LedgerEffect.of(tx,
      movements: movements, safeRows: safeRows, journals: journals);

  if (sales) await _purgeLoyalty(tx);
  await tx.deleteWhere('payment_allocations',
      "invoice_type = '${family.allocationType}'");
  await tx.deleteWhere('failed_autoposts',
      'reference_type IN (${_in({...family.journalTypes, ...family.safeTypes})})');
  await tx.deleteWhere('return_drafts', "kind = '${family.draftKind}'");
  await tx.deleteByIds('journal_entries', journals);
  await tx.deleteByIds('stock_movements', await tx.ids('stock_movements', movements));
  await tx.deleteByIds('safe_transactions', await tx.ids('safe_transactions', safeRows));
  if (sales) await _purgeTablePayments(tx);
  // A lot leaves with what created it: a purchase, or the return of a sale whose
  // item had no lots (`restoreBatchForReturn`).
  await tx.update(
      'product_batches',
      "quantity = 0, initial_quantity = 0, status = 'depleted'",
      sales
          ? "batch_number LIKE 'RTN-%' AND purchase_invoice_id IS NULL"
          : 'purchase_invoice_id IS NOT NULL');
  await tx.deleteByIds(family.table, await tx.ids(family.table, '1 = 1'));

  await effect.takeOut(tx, reason: family.reason);
}

Future<Set<int>> _journalsOf(
    MaintenanceTx tx, InvoiceFamily family, String safeRows) async {
  final sales = family.table == 'sales_invoices';
  final found = await tx.ids(
      'journal_entries',
      'reference_type IN (${_in(family.journalTypes)}) '
      // Entries of the invoice's own money rows are keyed by the money row.
      "OR (reference_type IN ('receipt', 'payment', 'payment_void') "
      'AND reference_id IN (SELECT id FROM safe_transactions WHERE $safeRows)) '
      // Exchange difference on settlement: +id is a sale, -id a purchase.
      "OR (reference_type = 'fx_realized_settlement' "
      'AND reference_id ${sales ? '>' : '<'} 0) '
      // An edited purchase drops its old money row and keeps both entries.
      "${sales ? '' : "OR (reference_type IN ('payment', 'payment_void') "
          'AND NOT EXISTS (SELECT 1 FROM safe_transactions t '
          'WHERE t.id = journal_entries.reference_id)) '}"
      "${sales ? "OR (reference_type = 'loyalty_expire' AND reference_id IN "
          '(SELECT id FROM loyalty_transactions WHERE $_saleLoyalty)) ' : ''}");

  // A reversal names the entry it reverses, and can be reversed itself.
  var frontier = found;
  final all = {...found};
  while (frontier.isNotEmpty) {
    final next = <int>{};
    for (final list in MaintenanceTx.lists(frontier)) {
      next.addAll(await tx.ids('journal_entries',
          "reference_type = 'reversal' AND reference_id IN ($list)"));
    }
    frontier = next.difference(all);
    all.addAll(frontier);
  }
  return all;
}

/// Points earned, used or taken back on a sale, and the expiry of such points.
const String _saleLoyalty = 'sale_id IS NOT NULL OR global_id IN '
    "(SELECT 'loy-exp-' || CAST(lot.id AS TEXT) FROM loyalty_transactions lot "
    'WHERE lot.sale_id IS NOT NULL)';

Future<void> _purgeLoyalty(MaintenanceTx tx) async {
  if (!tx.has('loyalty_transactions')) return;
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  final rows = await tx.select(
      'SELECT customer_id, program_id, '
      // A PostgreSQL SUM of a bigint is NUMERIC, which arrives as text.
      'CAST(SUM(CASE WHEN type IN (${_in(kLoyaltyNonBalanceTypes)}) '
      'THEN 0 ELSE points END) AS INTEGER) AS balance, '
      "CAST(SUM(CASE WHEN type IN ('earn', 'reverse', 'pending_release') "
      'THEN points ELSE 0 END) AS INTEGER) AS earned, '
      "CAST(SUM(CASE WHEN type = 'redeem' THEN -points ELSE 0 END) AS INTEGER) "
      'AS redeemed '
      'FROM loyalty_transactions WHERE $_saleLoyalty '
      'GROUP BY customer_id, program_id');
  for (final r in rows) {
    final where = 'customer_id = ${n(r['customer_id'])} '
        'AND program_id = ${n(r['program_id'])}';
    final now = await tx.select('SELECT current_balance, total_earned, '
        'total_redeemed FROM customer_loyalty_points WHERE $where');
    if (now.isEmpty) continue;
    int left(String column, Object? effect) {
      final v = n(now.first[column]) - n(effect);
      return v < 0 ? 0 : v;
    }

    await tx.update(
        'customer_loyalty_points',
        'current_balance = ${left('current_balance', r['balance'])}, '
            'total_earned = ${left('total_earned', r['earned'])}, '
            'total_redeemed = ${left('total_redeemed', r['redeemed'])}',
        where);
  }
  await tx.deleteWhere('loyalty_transactions', _saleLoyalty);
}

Future<void> _purgeTablePayments(MaintenanceTx tx) async {
  final orders = await tx.ids('table_order_payments', 'invoice_id IS NOT NULL',
      column: 'table_order_id');
  await tx.deleteWhere('table_order_payments', 'invoice_id IS NOT NULL');
  for (final list in MaintenanceTx.lists(orders)) {
    await tx.update(
        'table_orders',
        'paid_amount = (SELECT COALESCE(SUM(p.amount), 0) '
            'FROM table_order_payments p WHERE p.table_order_id = table_orders.id)',
        'id IN ($list)');
  }
}
