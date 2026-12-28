import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import 'sales_book.dart';
import 'sales_lookups.dart';
import 'sales_queries.dart';

/// خامات الوصفات المباعة في الفترة بتكلفتها وقت البيع، قبل المرتجعات (المرتجع
/// يُطرح تكلفته بتاريخه في تقارير الربح). التصنيف والصنف للصنف المباع.
class MaterialConsumptionSource implements ReportSource {
  MaterialConsumptionSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'material_consumption'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final queries = SalesQueries(db);
    final lookups = await SalesLookups.load(queries);
    final period = query.period!;
    final rows = await queries.select(
      'SELECT c.id AS id, inv.id AS invoice_id, inv.invoice_number AS number, '
      'inv.invoice_date AS at, COALESCE(inv.branch_id, w.branch_id) AS branch, '
      'c.warehouse_id AS warehouse, c.raw_material_id AS material, '
      'si.product_id AS product, c.consumed_qty AS qty, '
      'c.unit_cost_at_sale AS unit_cost, p.product_type AS pt '
      'FROM sale_bom_consumptions c '
      'JOIN sales_invoices inv ON inv.id = c.sale_invoice_id '
      'JOIN sales_invoice_items si ON si.id = c.sale_invoice_item_id '
      'LEFT JOIN warehouses w ON w.id = inv.warehouse_id '
      'LEFT JOIN products p ON p.id = c.raw_material_id '
      'WHERE ${queries.liveSale} '
      'AND inv.invoice_date >= ? AND inv.invoice_date < ? '
      'ORDER BY inv.id, c.id',
      [db.dateVar(period.start), db.dateVar(period.endExclusive)],
    );

    final byInvoice = <int, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      byInvoice.putIfAbsent(SalesQueries.intOf(r['invoice_id'])!, () => [])
          .add(r);
    }
    final facts = <ReportFact>[];
    for (final MapEntry(key: invoiceId, value: used) in byInvoice.entries) {
      double number(Object? v) => (v as num?)?.toDouble() ?? 0;
      final raw = [
        for (final r in used) number(r['qty']) * number(r['unit_cost']),
      ];
      final costs = apportion(
        await queries.postedCost([
          for (var i = 0; i < used.length; i++)
            (type: used[i]['pt'], cost: raw[i]),
        ]),
        raw,
      );
      for (var i = 0; i < used.length; i++) {
        final r = used[i];
        final branch = SalesQueries.intOf(r['branch']);
        final warehouse = SalesQueries.intOf(r['warehouse']);
        final product = SalesQueries.intOf(r['product'])!;
        if (!query.inBranchScope(branch) ||
            !query.accepts('warehouse', warehouse) ||
            !query.accepts('product', product) ||
            !query.accepts('category', lookups.categoryOf(product))) {
          continue;
        }
        final at = SalesQueries.momentOf(r['at']);
        facts.add(ReportFact(
          order: '${'${at.millisecondsSinceEpoch}'.padLeft(15, '0')}-'
              '${'${r['id']}'.padLeft(10, '0')}',
          cells: {
            ...lookups.product(product),
            ...lookups.material(SalesQueries.intOf(r['material'])!),
            'date': ReportCell.day(at),
            'document': ReportCell('${r['number']}', id: invoiceId),
            'branch': lookups.branch(branch),
            'warehouse': lookups.entity('warehouse', warehouse),
          },
          sums: {
            'consumed_quantity': scaled(number(r['qty'])),
            'consumed_cost': costs[i],
          },
          distinct: {'sales_count': invoiceId},
        ));
      }
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
