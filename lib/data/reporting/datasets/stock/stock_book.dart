import '../../../database/database.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';

/// رصيد صنف في مستودع.
typedef StockKey = ({int product, int warehouse});

class StockProduct {
  StockProduct(Map<String, dynamic> r)
      : id = SalesQueries.intOf(r['id'])!,
        cost = (r['cost_price'] as num?)?.toDouble() ?? 0,
        salePrice = (r['sale_price'] as num?)?.toDouble() ?? 0,
        minimum = (r['min_stock'] as num?)?.toDouble() ?? 0,
        isActive = r['is_active'] == true || r['is_active'] == 1,
        isDeleted = r['deleted_at'] != null;

  final int id;

  /// المتوسط المرجح الحالي: أساس التقييم وأساس مطابقة الأستاذ.
  final double cost;
  final double salePrice;
  final double minimum;
  final bool isActive;
  final bool isDeleted;

  int valueOf(double quantity) => minorOf(quantity * cost);
}

/// الأصناف المتعقَّبة وأرصدتها داخل نطاق الفروع والمستودعات.
class StockBook {
  StockBook._(this.sql, this.names, this._query);

  final SalesQueries sql;
  final SalesLookups names;
  final ReportQuery _query;
  final Map<int, StockProduct> products = {};
  final Map<int, int?> warehouseBranch = {};

  AppDatabase get db => sql.db;

  static Future<StockBook> load(AppDatabase db, ReportQuery query) async {
    final sql = SalesQueries(db);
    final out = StockBook._(sql, await SalesLookups.load(sql), query);
    for (final r in await sql.select(
        'SELECT id, cost_price, sale_price, min_stock, is_active, deleted_at '
        'FROM products WHERE track_inventory = ${db.sqlBool(true)} '
        'ORDER BY id')) {
      final product = StockProduct(r);
      out.products[product.id] = product;
    }
    for (final r in await sql.select('SELECT id, branch_id FROM warehouses')) {
      out.warehouseBranch[SalesQueries.intOf(r['id'])!] =
          SalesQueries.intOf(r['branch_id']);
    }
    return out;
  }

  bool inScope(int? warehouse) =>
      _query.inBranchScope(warehouseBranch[warehouse]) &&
      _query.accepts('warehouse', warehouse);

  /// صنف متعقَّب تقبله فلاتر الصنف والتصنيف.
  bool wants(int product) =>
      products.containsKey(product) &&
      _query.accepts('product', product) &&
      _query.accepts('category', names.categoryOf(product));

  /// الأرصدة قبل [moment]، أو الآن: الرصيد الحالي ناقص حركات ما بعده.
  Future<Map<StockKey, double>> quantities([DateTime? moment]) async {
    final out = <StockKey, double>{};
    void add(Map<String, dynamic> r, int sign) {
      final key = (
        product: SalesQueries.intOf(r['product_id'])!,
        warehouse: SalesQueries.intOf(r['warehouse_id'])!,
      );
      if (!inScope(key.warehouse) || !products.containsKey(key.product)) return;
      out[key] =
          (out[key] ?? 0) + sign * ((r['q'] as num?)?.toDouble() ?? 0);
    }

    for (final r in await sql.select(
        'SELECT product_id, warehouse_id, quantity AS q '
        'FROM inventory_balances')) {
      add(r, 1);
    }
    if (moment != null) {
      for (final r in await sql.select(
          'SELECT product_id, warehouse_id, SUM(quantity) AS q '
          'FROM stock_movements WHERE deleted_at IS NULL AND created_at >= ? '
          'GROUP BY product_id, warehouse_id',
          [db.dateVar(moment)])) {
        add(r, -1);
      }
    }
    return out;
  }

  /// قيمة الرصيد صفر حين لا يبقى منه غير أثر الكسور العشرية.
  static bool isZero(double quantity) => quantity.abs() < 1e-6;
}
