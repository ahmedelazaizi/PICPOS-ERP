import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import 'sales_book.dart';
import 'sales_documents_source.dart';
import 'sales_loader.dart';
import 'sales_lookups.dart';

/// صف لكل سطر صنف، والمرتجع بسطر سالب.
class SalesLinesSource implements ReportSource {
  SalesLinesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'sales_lines'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await SalesLoader(db).load(query, returnLines: true);
    final lookups = book.lookups;
    return [
      for (final d in book.documents)
        for (var i = 0; i < d.lines.length; i++)
          if (query.accepts('product', d.lines[i].productId) &&
              query.accepts(
                  'category', lookups.categoryOf(d.lines[i].productId)))
            _fact(d, d.lines[i], i, lookups),
    ];
  }

  static ReportFact _fact(
    SaleDocument d,
    SaleLine line,
    int index,
    SalesLookups lookups,
  ) {
    // مبالغ حدث المرتجع تُطرح؛ وحدث الإلغاء سالب في نفسه فيعود موجباً.
    final sign = d.isReturn ? -1 : 1;
    final meal = line.mealProductId;
    // كمية الوجبة على سطرها؛ مكوّناتها تضيف إليها القيمة وحدها.
    final asSold = meal == null ? scaled(line.quantityBase) : 0;
    final fact = ReportFact(order: factOrder(d, index), cells: {
      'date': ReportCell.day(d.date),
      'month': ReportCell.month(d.date),
      'document': documentCell(d),
      'branch': lookups.branch(d.branchId),
      'warehouse': lookups.entity('warehouse', d.warehouseId),
      'user': lookups.entity('user', d.userId),
      'customer': lookups.customer(d.customerId),
      'rep': lookups.rep(d.repId),
      ...lookups.product(line.productId),
      'sold_item': lookups.product(meal ?? line.productId)['product']!,
    });
    fact.sums
      ..['line_net_sales'] = sign * line.net
      ..['line_tax'] = sign * line.tax
      ..['sales_cost'] = sign * line.cost
      ..['line_gross_profit'] = sign * (line.net - line.cost);
    if (d.isReturn) {
      fact.sums
        ..['returned_quantity'] = scaled(line.quantityBase)
        ..['returned_item_quantity'] = asSold;
    } else {
      fact.sums
        ..['sold_quantity'] = scaled(line.quantityBase)
        ..['sold_item_quantity'] = asSold
        ..['line_discount'] = line.discount;
      fact.distinct['sales_count'] = d.key;
    }
    return fact;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
