import '../../../../domain/reporting/reporting.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_queries.dart';
import 'stock_book.dart';

/// صف لكل صنف على كل مستودعات النطاق: الراكد، وإعادة الطلب، والدوران.
class StockProductsSource implements ReportSource {
  StockProductsSource(this.db);

  final AppDatabase db;

  static const int _defaultIdleDays = 90;

  @override
  Set<String> get datasetIds => const {'stock_products'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await StockBook.load(db, query);
    final state = query.filters['stock_state'];
    final idle = (query.filters['days_without_sale'] as num?)?.toInt() ??
        _defaultIdleDays;
    final today = query.asOf ?? DateTime.now();
    final now = _perProduct(await book.quantities());
    final period = query.period;
    final open = period == null
        ? const <int, double>{}
        : _perProduct(await book.quantities(period.start));
    final close = period == null
        ? const <int, double>{}
        : _perProduct(await book.quantities(period.endExclusive));
    final sold = period == null
        ? const <int, int>{}
        : await _soldCost(book, period);
    final lastSale = await _lastSales(book);
    final moved = await _movementDates(book);

    final facts = <ReportFact>[];
    for (final product in book.products.values) {
      final id = product.id;
      if (product.isDeleted || !book.wants(id)) continue;
      final quantity = now[id] ?? 0;
      final sale = lastSale[id];
      // ما لم يُبع قط يُحسب ركوده من أول حركة له.
      final since = sale ?? moved[id]?.first;
      final shortage = product.minimum - quantity;
      final cost = sold[id] ?? 0;
      final average = divideMinor(
          product.valueOf(open[id] ?? 0) + product.valueOf(close[id] ?? 0), 2)!;
      final wanted = switch (state) {
        'stagnant' => quantity > 0 &&
            !StockBook.isZero(quantity) &&
            since != null &&
            calendarDays(since, today) >= idle,
        'below_minimum' => product.isActive &&
            product.minimum > 0 &&
            quantity <= product.minimum,
        _ => cost != 0 || average != 0,
      };
      if (!wanted) continue;
      final fact = ReportFact(order: '$id'.padLeft(10, '0'), cells: {
        ...book.names.product(id),
        if (sale != null) 'last_sale_date': ReportCell.day(sale),
        if (moved[id] != null)
          'last_movement_date': ReportCell.day(moved[id]!.last),
      }, sums: {
        'stock_quantity': scaled(quantity),
        'stock_unit_cost': minorOf(product.cost),
        'stock_value': product.valueOf(quantity),
        'minimum_quantity': scaled(product.minimum),
        'shortage_quantity': scaled(shortage > 0 ? shortage : 0),
        if (sale != null) 'days_since_last_sale': calendarDays(sale, today),
        'turnover_cost': cost,
        'average_stock_value': average,
      });
      fact.distinct['products_count'] = id;
      facts.add(fact);
    }
    return facts;
  }

  static Map<int, double> _perProduct(Map<StockKey, double> quantities) {
    final out = <int, double>{};
    for (final MapEntry(:key, :value) in quantities.entries) {
      out[key.product] = (out[key.product] ?? 0) + value;
    }
    return out;
  }

  /// آخر بيع محتسب للصنف، مبيعاً بنفسه أو خامةً في وصفة.
  static Future<Map<int, DateTime>> _lastSales(StockBook book) async {
    final live = book.sql.liveSale;
    final out = <int, DateTime>{};
    for (final sql in [
      'SELECT si.product_id AS product, inv.warehouse_id, '
          'MAX(inv.invoice_date) AS d FROM sales_invoice_items si '
          'JOIN sales_invoices inv ON inv.id = si.invoice_id '
          'WHERE $live GROUP BY si.product_id, inv.warehouse_id',
      'SELECT c.raw_material_id AS product, inv.warehouse_id, '
          'MAX(inv.invoice_date) AS d FROM sale_bom_consumptions c '
          'JOIN sales_invoices inv ON inv.id = c.sale_invoice_id '
          'WHERE $live GROUP BY c.raw_material_id, inv.warehouse_id',
    ]) {
      for (final r in await book.sql.select(sql)) {
        if (!book.inScope(SalesQueries.intOf(r['warehouse_id']))) continue;
        final product = SalesQueries.intOf(r['product'])!;
        final date = SalesQueries.momentOf(r['d']);
        final known = out[product];
        if (known == null || date.isAfter(known)) out[product] = date;
      }
    }
    return out;
  }

  static Future<Map<int, ({DateTime first, DateTime last})>> _movementDates(
    StockBook book,
  ) async {
    final out = <int, ({DateTime first, DateTime last})>{};
    for (final r in await book.sql.select(
        'SELECT product_id, warehouse_id, MIN(created_at) AS a, '
        'MAX(created_at) AS b FROM stock_movements WHERE deleted_at IS NULL '
        'GROUP BY product_id, warehouse_id')) {
      if (!book.inScope(SalesQueries.intOf(r['warehouse_id']))) continue;
      final product = SalesQueries.intOf(r['product_id'])!;
      final a = SalesQueries.momentOf(r['a']);
      final b = SalesQueries.momentOf(r['b']);
      final known = out[product];
      out[product] = known == null
          ? (first: a, last: b)
          : (
              first: a.isBefore(known.first) ? a : known.first,
              last: b.isAfter(known.last) ? b : known.last,
            );
    }
    return out;
  }

  /// تكلفة ما خرج بالبيع في الفترة ناقص ما عاد، من حركات المخزون.
  static Future<Map<int, int>> _soldCost(
    StockBook book,
    ReportPeriod period,
  ) async {
    final net = <int, double>{};
    for (final r in await book.sql.select(
        'SELECT product_id, warehouse_id, SUM(quantity * unit_cost) AS v '
        'FROM stock_movements WHERE deleted_at IS NULL '
        'AND created_at >= ? AND created_at < ? AND (movement_type IN '
        "('sale', 'sale_auto_deplete', 'sale_auto_deplete_return', "
        "'legacy_sale', 'return', 'return_cancel', 'sale_finished_refund') "
        "OR (movement_type IN "
        "('edit_reversal', 'edit_adjustment', 'void_reversal') "
        "AND reference_type LIKE 'sales%')) "
        'GROUP BY product_id, warehouse_id',
        [book.db.dateVar(period.start), book.db.dateVar(period.endExclusive)])) {
      if (!book.inScope(SalesQueries.intOf(r['warehouse_id']))) continue;
      final product = SalesQueries.intOf(r['product_id'])!;
      net[product] = (net[product] ?? 0) - ((r['v'] as num?)?.toDouble() ?? 0);
    }
    return {for (final e in net.entries) e.key: minorOf(e.value)};
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
