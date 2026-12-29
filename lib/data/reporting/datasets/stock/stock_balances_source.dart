import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';
import 'stock_book.dart';

/// رصيد كل صنف في كل مستودع، الآن أو في نهاية يوم.
///
/// القيمة بالمتوسط المرجح الحالي حتى لتاريخ ماضٍ: لا تكلفة تاريخية مخزَّنة.
class StockBalancesSource implements ReportSource {
  StockBalancesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'stock_balances'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await StockBook.load(db, query);
    final quantities = await book.quantities(query.asOfEnd);
    final facts = <ReportFact>[];
    for (final MapEntry(:key, value: quantity) in quantities.entries) {
      if (StockBook.isZero(quantity) || !book.wants(key.product)) continue;
      final product = book.products[key.product]!;
      final value = product.valueOf(quantity);
      final sale = minorOf(quantity * product.salePrice);
      final fact = ReportFact(
        order: '${'${key.product}'.padLeft(10, '0')}-'
            '${'${key.warehouse}'.padLeft(10, '0')}',
        cells: {
          ...book.names.product(key.product),
          'warehouse': book.names.entity('warehouse', key.warehouse),
          'branch': book.names.branch(book.warehouseBranch[key.warehouse]),
        },
        sums: {
          'stock_quantity': scaled(quantity),
          'stock_unit_cost': minorOf(product.cost),
          'stock_value': value,
          'stock_sale_value': sale,
          'expected_profit': sale - value,
        },
      );
      fact.distinct['products_count'] = key.product;
      facts.add(fact);
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}

/// دفعات لها رصيد: المنتهية، أو التي تنتهي خلال المدة.
class StockBatchesSource implements ReportSource {
  StockBatchesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'stock_batches'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await StockBook.load(db, query);
    final today = query.asOf ?? DateTime.now();
    final within = (query.filters['days_to_expiry'] as num?)?.toInt() ?? 30;
    final facts = <ReportFact>[];
    for (final r in await book.sql.select(
        'SELECT id, product_id, warehouse_id, batch_number, expiry_date, '
        'quantity, unit_cost FROM product_batches WHERE quantity > 0 '
        'ORDER BY id')) {
      final id = SalesQueries.intOf(r['id'])!;
      final product = SalesQueries.intOf(r['product_id'])!;
      final warehouse = SalesQueries.intOf(r['warehouse_id'])!;
      if (!book.inScope(warehouse) || !book.wants(product)) continue;
      final expiry = SalesQueries.momentOf(r['expiry_date']);
      final left = calendarDays(today, expiry);
      final state = left < 0 ? 'expired' : (left <= within ? 'expiring' : '');
      if (!query.accepts('expiry_state', state)) continue;
      final quantity = (r['quantity'] as num).toDouble();
      final fact = ReportFact(order: '$id'.padLeft(10, '0'), cells: {
        ...book.names.product(product),
        'warehouse': book.names.entity('warehouse', warehouse),
        'branch': book.names.branch(book.warehouseBranch[warehouse]),
        'batch': ReportCell('${r['batch_number']}', key: id, id: id),
        'expiry_date': ReportCell.day(expiry),
      }, sums: {
        'batch_quantity': scaled(quantity),
        'batch_value':
            minorOf(quantity * ((r['unit_cost'] as num?)?.toDouble() ?? 0)),
        'days_left': left,
      });
      fact.distinct['products_count'] = product;
      facts.add(fact);
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
