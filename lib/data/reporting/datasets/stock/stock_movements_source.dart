import '../../../../core/i18n/tr.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';
import 'stock_book.dart';

String movementTypeLabel(String type) => switch (type) {
      'purchase' => tr('شراء'),
      'purchase_return' => tr('مرتجع مشتريات'),
      'purchase_return_reverse' => tr('إلغاء مرتجع مشتريات'),
      'sale' || 'legacy_sale' => tr('مبيعات'),
      'return' => tr('مرتجع'),
      'return_cancel' => tr('إلغاء مرتجع'),
      'void_reversal' => tr('عكس إلغاء'),
      'edit_reversal' || 'edit_adjustment' => tr('تعديل مستند'),
      'adjustment' || 'cycle_count' => tr('تسوية'),
      'waste' || 'damage' || 'write_off' || 'loss' => tr('إتلاف'),
      'opening_stock' => tr('رصيد افتتاحي'),
      'transfer_in' => tr('تحويل وارد'),
      'transfer_out' => tr('تحويل صادر'),
      'bond_in' => tr('سند إدخال'),
      'bond_out' => tr('سند إخراج'),
      'sale_auto_deplete' => tr('استهلاك وصفة'),
      'sale_auto_deplete_return' => tr('إرجاع استهلاك وصفة'),
      'bin_move' => tr('نقل داخل المستودع'),
      _ => type,
    };

/// حركات الفترة، ولكل منها رصيد الصنف في مستودعه بعدها بترتيب تاريخها.
class StockMovementsSource implements ReportSource {
  StockMovementsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'stock_movements'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await StockBook.load(db, query);
    final period = query.period!;
    final running = await book.quantities(period.start);
    final rows = await book.sql.select(
      'SELECT * FROM stock_movements WHERE deleted_at IS NULL '
      'AND created_at >= ? AND created_at < ? ORDER BY created_at, id',
      [db.dateVar(period.start), db.dateVar(period.endExclusive)],
    );
    final documents = await _documents(book.sql, rows);
    final facts = <ReportFact>[];
    var sequence = 0;
    for (final r in rows) {
      final id = SalesQueries.intOf(r['id'])!;
      final product = SalesQueries.intOf(r['product_id'])!;
      final warehouse = SalesQueries.intOf(r['warehouse_id'])!;
      if (!book.inScope(warehouse) || !book.products.containsKey(product)) {
        continue;
      }
      final quantity = (r['quantity'] as num).toDouble();
      final key = (product: product, warehouse: warehouse);
      final after = (running[key] ?? 0) + quantity;
      running[key] = after;
      sequence++;
      final type = '${r['movement_type']}';
      final user = SalesQueries.intOf(r['user_id']);
      if (!book.wants(product) ||
          !query.accepts('movement_type', type) ||
          !query.accepts('user', user)) {
        continue;
      }
      final moment = SalesQueries.momentOf(r['created_at']);
      final cost = (r['unit_cost'] as num?)?.toDouble() ?? 0;
      final reference = '${r['reference_type']}:${r['reference_id']}';
      final fact = ReportFact(order: '$sequence'.padLeft(10, '0'), cells: {
        // جزء الثانية يحفظ ترتيب الحركات المتزامنة.
        'date_time':
            ReportCell(moment.add(Duration(microseconds: sequence)), key: id),
        'date': ReportCell.day(moment),
        'movement_type': ReportCell(movementTypeLabel(type), key: type),
        'document': ReportCell(
            r['reference_type'] == null
                ? ''
                : documents[reference] ??
                    '${r['reference_type']} #${r['reference_id']}',
            key: reference,
            id: SalesQueries.intOf(r['reference_id'])),
        ...book.names.product(product),
        'warehouse': book.names.entity('warehouse', warehouse),
        'branch': book.names.branch(book.warehouseBranch[warehouse]),
        'user': book.names.entity('user', user),
        'description': ReportCell(r['notes'] as String?),
      }, sums: {
        'quantity_in': quantity > 0 ? scaled(quantity) : 0,
        'quantity_out': quantity < 0 ? scaled(-quantity) : 0,
        'movement_unit_cost': minorOf(cost),
        'movement_value': minorOf(quantity * cost),
        'quantity_after': scaled(after),
      });
      fact.distinct['movements_count'] = id;
      facts.add(fact);
    }
    return facts;
  }

  static const Map<String, (String, String)> _numbered = {
    'sales_invoice': ('sales_invoices', 'invoice_number'),
    'sales_invoice_void': ('sales_invoices', 'invoice_number'),
    'sales_return': ('sales_invoices', 'invoice_number'),
    'purchase_invoice': ('purchase_invoices', 'invoice_number'),
    'purchase_return': ('purchase_invoices', 'invoice_number'),
    'purchase_return_reverse': ('purchase_invoices', 'invoice_number'),
  };

  static Future<Map<String, String>> _documents(
    SalesQueries sql,
    Rows rows,
  ) async {
    final out = <String, String>{};
    for (final MapEntry(key: type, value: (table, column))
        in _numbered.entries) {
      final ids = [
        for (final r in rows)
          if (r['reference_type'] == type && r['reference_id'] != null)
            SalesQueries.intOf(r['reference_id'])!,
      ];
      for (final r in await sql.selectByIds(
          'SELECT id, $column AS number FROM $table WHERE id IN (?*)', ids)) {
        out['$type:${r['id']}'] = '${r['number']}';
      }
    }
    return out;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// أسطر الجرد المباشر والجرد الدوري: الدفتري والفعلي والفرق.
class StocktakeSource implements ReportSource {
  StocktakeSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'stocktake_lines'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await StockBook.load(db, query);
    final period = query.period!;
    final bound = [
      db.dateVar(period.start),
      db.dateVar(period.endExclusive),
    ];
    final facts = <ReportFact>[];
    for (final (prefix, label, sql) in [
      (
        'a',
        tr('جرد'),
        'SELECT i.id, i.product_id, i.expected_quantity AS expected, '
            'i.actual_quantity AS counted, i.difference, a.id AS head, '
            'a.audit_date AS moment, a.warehouse_id, a.created_by AS by_user, '
            'a.status FROM stock_audit_items i '
            'JOIN stock_audits a ON a.id = i.audit_id '
            'WHERE a.deleted_at IS NULL AND i.deleted_at IS NULL '
            'AND a.audit_date >= ? AND a.audit_date < ? ORDER BY i.id',
      ),
      (
        'c',
        tr('جرد دوري'),
        'SELECT i.id, i.product_id, i.expected_qty AS expected, '
            'i.counted_qty AS counted, i.variance AS difference, t.id AS head, '
            't.task_date AS moment, p.warehouse_id, t.assigned_to AS by_user, '
            't.status FROM cycle_count_items i '
            'JOIN cycle_count_tasks t ON t.id = i.task_id '
            'JOIN cycle_count_plans p ON p.id = t.plan_id '
            'WHERE t.deleted_at IS NULL AND i.deleted_at IS NULL '
            'AND i.counted_qty IS NOT NULL '
            'AND t.task_date >= ? AND t.task_date < ? ORDER BY i.id',
      ),
    ]) {
      for (final r in await book.sql.select(sql, bound)) {
        final product = SalesQueries.intOf(r['product_id'])!;
        final warehouse = SalesQueries.intOf(r['warehouse_id']);
        final user = SalesQueries.intOf(r['by_user']);
        if (!book.inScope(warehouse) ||
            !book.wants(product) ||
            !query.accepts('user', user)) {
          continue;
        }
        final head = SalesQueries.intOf(r['head'])!;
        final expected = (r['expected'] as num?)?.toDouble() ?? 0;
        final counted = (r['counted'] as num?)?.toDouble() ?? 0;
        facts.add(ReportFact(
          order: '$prefix-${'${r['id']}'.padLeft(10, '0')}',
          cells: {
            'stocktake':
                ReportCell('$label #$head', key: '$prefix$head', id: head),
            'date': ReportCell.day(SalesQueries.momentOf(r['moment'])),
            ...book.names.product(product),
            'warehouse': book.names.entity('warehouse', warehouse),
            'branch': book.names.branch(book.warehouseBranch[warehouse]),
            'user': book.names.entity('user', user),
            'status': ReportCell('${r['status']}'),
          },
          sums: {
            'expected_quantity': scaled(expected),
            'counted_quantity': scaled(counted),
            'stocktake_difference': scaled(
                (r['difference'] as num?)?.toDouble() ?? counted - expected),
          },
        ));
      }
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
