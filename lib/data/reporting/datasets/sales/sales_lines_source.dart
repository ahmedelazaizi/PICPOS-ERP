import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import 'sales_book.dart';
import 'sales_documents_source.dart';
import 'sales_loader.dart';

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
    // خلايا الصنف مرّةً لكل صنف، وخلايا المستند مرّةً لكل مستند: عشراتُ آلاف
    // الأسطر كانت تعيد بناءَ التواريخ والأسماء نفسِها.
    final products = <int, Map<String, ReportCell>>{};
    Map<String, ReportCell> product(int id) =>
        products[id] ??= lookups.product(id);
    final out = <ReportFact>[];
    for (final d in book.documents) {
      Map<String, ReportCell>? head;
      for (var i = 0; i < d.lines.length; i++) {
        final line = d.lines[i];
        if (!query.accepts('product', line.productId) ||
            !query.accepts('category', lookups.categoryOf(line.productId))) {
          continue;
        }
        head ??= {
          'date': ReportCell.day(d.date),
          'month': ReportCell.month(d.date),
          'document': documentCell(d),
          'branch': lookups.branch(d.branchId),
          'warehouse': lookups.entity('warehouse', d.warehouseId),
          'user': lookups.entity('user', d.userId),
          'customer': lookups.customer(d.customerId),
          'rep': lookups.rep(d.repId),
        };
        out.add(_fact(d, line, i, head, product));
      }
    }
    return out;
  }

  static ReportFact _fact(
    SaleDocument d,
    SaleLine line,
    int index,
    Map<String, ReportCell> head,
    Map<String, ReportCell> Function(int id) product,
  ) {
    // مبالغ حدث المرتجع تُطرح؛ وحدث الإلغاء سالب في نفسه فيعود موجباً.
    final sign = d.isReturn ? -1 : 1;
    final meal = line.mealProductId;
    // كمية الوجبة على سطرها؛ مكوّناتها تضيف إليها القيمة وحدها.
    final asSold = meal == null ? scaled(line.quantityBase) : 0;
    final fact = ReportFact(order: factOrder(d, index), cells: {
      ...head,
      ...product(line.productId),
      'sold_item': product(meal ?? line.productId)['product']!,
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
