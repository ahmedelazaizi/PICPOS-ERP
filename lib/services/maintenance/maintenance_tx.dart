import 'package:drift/drift.dart';

import '../../data/database/database.dart';

/// One foreign key: `child.column` points at `parent.id`.
typedef ForeignKey = ({String child, String column, String parent, bool nullable});

/// Links the application relies on that a server may have been created without
/// (a table built by the raw fallback path carries no `REFERENCES`).
const List<ForeignKey> _knownLinks = [
  (child: 'journal_entry_lines', column: 'entry_id', parent: 'journal_entries', nullable: false),
  (child: 'sales_invoice_items', column: 'invoice_id', parent: 'sales_invoices', nullable: false),
  (child: 'sales_invoice_payment_parts', column: 'invoice_id', parent: 'sales_invoices', nullable: false),
  (child: 'sale_bom_consumptions', column: 'sale_invoice_id', parent: 'sales_invoices', nullable: false),
  (child: 'delivery_notes', column: 'invoice_id', parent: 'sales_invoices', nullable: false),
  (child: 'delivery_note_items', column: 'note_id', parent: 'delivery_notes', nullable: false),
  (child: 'e_invoice_submissions', column: 'sale_id', parent: 'sales_invoices', nullable: false),
  (child: 'e_invoice_status_log', column: 'submission_id', parent: 'e_invoice_submissions', nullable: false),
  (child: 'work_orders', column: 'invoice_id', parent: 'sales_invoices', nullable: true),
  (child: 'quotations', column: 'converted_to_invoice_id', parent: 'sales_invoices', nullable: true),
  (child: 'sales_orders', column: 'converted_to_invoice_id', parent: 'sales_invoices', nullable: true),
  (child: 'table_order_payments', column: 'invoice_id', parent: 'sales_invoices', nullable: true),
  (child: 'party_follow_ups', column: 'invoice_id', parent: 'sales_invoices', nullable: true),
  (child: 'route_visits', column: 'sale_id', parent: 'sales_invoices', nullable: true),
  (child: 'purchase_invoice_items', column: 'invoice_id', parent: 'purchase_invoices', nullable: false),
  (child: 'purchase_returns', column: 'original_invoice_id', parent: 'purchase_invoices', nullable: false),
  (child: 'import_purchase_details', column: 'purchase_invoice_id', parent: 'purchase_invoices', nullable: false),
  (child: 'landed_cost_sheets', column: 'purchase_invoice_id', parent: 'purchase_invoices', nullable: false),
  (child: 'landed_cost_items', column: 'sheet_id', parent: 'landed_cost_sheets', nullable: false),
  (child: 'landed_cost_allocations', column: 'sheet_id', parent: 'landed_cost_sheets', nullable: false),
  (child: 'purchase_orders', column: 'converted_to_invoice_id', parent: 'purchase_invoices', nullable: true),
  (child: 'product_batches', column: 'purchase_invoice_id', parent: 'purchase_invoices', nullable: true),
  (child: 'payments', column: 'safe_transaction_id', parent: 'safe_transactions', nullable: true),
];

/// A settled table payment must carry its invoice (CHECK constraint), so the
/// row goes with the invoice instead of being unlinked.
bool _goesWithParent(ForeignKey k) =>
    !k.nullable ||
    (k.child == 'table_order_payments' && k.column == 'invoice_id');

/// Exact deletes inside the one maintenance transaction, on SQLite and
/// PostgreSQL alike. Row counts collect in [counts] by table name.
class MaintenanceTx {
  MaintenanceTx._(this.db, this.tables, this.links);

  final AppDatabase db;
  final Set<String> tables;
  final List<ForeignKey> links;
  final Map<String, int> counts = {};

  static const int _chunk = 500;

  static Future<MaintenanceTx> open(AppDatabase db) async {
    final names = await db.customSelect(db.isPostgres
            ? 'SELECT CAST(table_name AS TEXT) AS name '
                'FROM information_schema.tables '
                'WHERE table_schema = current_schema()'
            : "SELECT name FROM sqlite_master WHERE type = 'table' "
                "AND name NOT LIKE 'sqlite_%'")
        .get();
    final tables = {for (final r in names) r.data['name'] as String};

    final rows = await db.customSelect(db.isPostgres
            ? 'SELECT CAST(child.relname AS TEXT) AS child, '
                'CAST(att.attname AS TEXT) AS col, '
                'CAST(parent.relname AS TEXT) AS parent, '
                'att.attnotnull AS required '
                'FROM pg_constraint con '
                'JOIN pg_class child ON child.oid = con.conrelid '
                'JOIN pg_class parent ON parent.oid = con.confrelid '
                'JOIN pg_namespace ns ON ns.oid = child.relnamespace '
                'JOIN pg_attribute att ON att.attrelid = con.conrelid '
                'AND att.attnum = con.conkey[1] '
                "WHERE con.contype = 'f' AND ns.nspname = current_schema()"
            : 'SELECT m.name AS child, f."from" AS col, f."table" AS parent, '
                '(SELECT t."notnull" FROM pragma_table_info(m.name) t '
                'WHERE t.name = f."from") AS required '
                'FROM sqlite_master m JOIN pragma_foreign_key_list(m.name) f '
                "WHERE m.type = 'table'")
        .get();
    final byColumn = <String, ForeignKey>{
      for (final k in _knownLinks)
        if (tables.contains(k.child) && tables.contains(k.parent))
          '${k.child}.${k.column}': k,
      for (final r in rows)
        '${r.data['child']}.${r.data['col']}': (
          child: r.data['child'] as String,
          column: r.data['col'] as String,
          parent: r.data['parent'] as String,
          nullable: r.data['required'] != true && r.data['required'] != 1,
        ),
    };
    return MaintenanceTx._(db, tables, byColumn.values.toList());
  }

  bool has(String table) => tables.contains(table);

  Future<bool> hasColumn(String table, String column) async {
    if (!has(table)) return false;
    final rows = await db.customSelect(
      db.isPostgres
          ? 'SELECT 1 FROM information_schema.columns WHERE table_schema = '
              'current_schema() AND table_name = ? AND column_name = ?'
          : 'SELECT 1 FROM pragma_table_info(?) WHERE name = ?',
      variables: [Variable<String>(table), Variable<String>(column)],
    ).get();
    return rows.isNotEmpty;
  }

  Future<List<Map<String, Object?>>> select(String sql) async =>
      [for (final r in await db.customSelect(sql).get()) r.data];

  Future<int> count(String table, [String where = '1 = 1']) async {
    if (!has(table)) return 0;
    final r = await select('SELECT COUNT(*) AS n FROM $table WHERE $where');
    return (r.single['n']! as num).toInt();
  }

  Future<Set<int>> ids(String table, String where, {String column = 'id'}) async {
    if (!has(table)) return {};
    final rows = await select(
        'SELECT DISTINCT $column AS id FROM $table WHERE ($where) AND $column IS NOT NULL');
    return {for (final r in rows) (r['id']! as num).toInt()};
  }

  /// [ids] as SQL lists short enough for one statement.
  static Iterable<String> lists(Iterable<int> ids) sync* {
    final all = ids.toList();
    for (var i = 0; i < all.length; i += _chunk) {
      yield all
          .sublist(i, i + _chunk > all.length ? all.length : i + _chunk)
          .join(',');
    }
  }

  Future<int> update(String table, String set, String where) =>
      db.customUpdate('UPDATE $table SET $set WHERE $where');

  /// Deletes every row of [table] matching [where]; nothing may point at it.
  Future<int> deleteWhere(String table, String where) async {
    if (!has(table)) return 0;
    final n = await db.customUpdate('DELETE FROM $table WHERE $where');
    if (n > 0) counts[table] = (counts[table] ?? 0) + n;
    return n;
  }

  /// Deletes exactly [ids] from [table]. Rows that make no sense without them
  /// go first; an optional link to them is cleared and its document stays.
  Future<void> deleteByIds(String table, Set<int> ids) async {
    if (ids.isEmpty || !has(table)) return;
    for (final k in links) {
      if (k.parent != table || k.child == table) continue;
      for (final list in lists(ids)) {
        final where = '${k.column} IN ($list)';
        if (!_goesWithParent(k)) {
          await update(k.child, '${k.column} = NULL', where);
        } else if (await count(k.child, where) > 0) {
          await deleteByIds(k.child, await this.ids(k.child, where));
        }
      }
    }
    for (final list in lists(ids)) {
      await deleteWhere(table, 'id IN ($list)');
    }
  }
}
