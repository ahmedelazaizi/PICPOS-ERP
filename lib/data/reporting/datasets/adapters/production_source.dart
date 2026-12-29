import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

/// أوامر الإنتاج بتاريخ بدئها. التكلفة الفعلية ما كُتب على الأمر عند إتمامه.
class ProductionOrdersSource implements ReportSource {
  ProductionOrdersSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'production_orders'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final period = query.period!;
    final orders = await (db.select(db.manufacturingOrders)
          ..where((o) =>
              o.deletedAt.isNull() &
              o.startDate.isBiggerOrEqualValue(period.start) &
              o.startDate.isSmallerThanValue(period.endExclusive))
          ..orderBy([(o) => OrderingTerm.asc(o.id)]))
        .get();
    final sql = SalesQueries(db);
    final names = await SalesLookups.load(sql);
    final products = {
      for (final r in await sql.selectByIds(
          'SELECT id, finished_product_id AS product FROM bill_of_materials '
          'WHERE id IN (?*)',
          [for (final o in orders) o.bomId]))
        SalesQueries.intOf(r['id'])!: SalesQueries.intOf(r['product'])!,
    };
    final branches = {
      for (final r
          in await sql.select('SELECT id, branch_id FROM warehouses'))
        SalesQueries.intOf(r['id'])!: SalesQueries.intOf(r['branch_id']),
    };

    final facts = <ReportFact>[];
    for (final order in orders) {
      final product = products[order.bomId];
      final branch = branches[order.warehouseId];
      if (!query.inBranchScope(branch) ||
          !query.accepts('warehouse', order.warehouseId) ||
          !query.accepts('product', product) ||
          !query.accepts('production_status', order.status)) {
        continue;
      }
      // التكاليف الإضافية بقاعدة إتمام الأمر: بنود التكلفة وإلا حقل الأمر.
      final costs = (await db.getMfgOrderCosts(order.id))
          .fold<double>(0, (a, c) => a + c.amount);
      facts.add(ReportFact(order: sequence(order.id), cells: {
        'document': ReportCell(order.orderNumber, id: order.id),
        'date': ReportCell.day(order.startDate),
        if (product != null) 'product': names.product(product)['product']!,
        'warehouse': names.entity('warehouse', order.warehouseId),
        'branch': names.branch(branch),
        'status':
            SalesLookups.choice('production_status', order.status),
      }, sums: {
        'ordered_quantity': scaled(order.orderedQty),
        'produced_quantity': scaled(order.producedQty),
        'additional_cost':
            minorOf(costs > 0 ? costs : order.additionalCosts),
        'production_cost': minorOf(order.totalCost),
      })
        ..distinct['production_count'] = order.id);
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
