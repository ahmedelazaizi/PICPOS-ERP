import '../../../../core/constants/payment_methods.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';

/// فاتورة شراء محتسبة، أو مستند مرتجع شراء. المال وحدات صغرى.
class PurchaseDocument {
  PurchaseDocument(this.row, {required this.isReturn});

  final Map<String, dynamic> row;
  final bool isReturn;

  int get id => SalesQueries.intOf(row['id'])!;
  int get invoiceId => SalesQueries.intOf(row['invoice_id'])!;
  String get number => '${row['invoice_number']}';
  DateTime get date => SalesQueries.momentOf(row['moment']);
  int? get branchId => SalesQueries.intOf(row['eff_branch']);
  int? get warehouseId => SalesQueries.intOf(row['warehouse_id']);
  int? get supplierId => SalesQueries.intOf(row['supplier_id']);
  int? get costCenterId => SalesQueries.intOf(row['cost_center_id']);
  int? get currencyId => SalesQueries.intOf(row['currency_id']);
  int get total => minorOf(row['total']);
  int get tax => minorOf(row['tax']);
  int get beforeTax => total - tax;
  String get method =>
      PaymentMethods.canonical(row['payment_method'] as String?);

  /// المستند، ثم الجزء (السطر)، لحسم تعادل الفرز.
  String order([int part = 0]) =>
      '${'${date.millisecondsSinceEpoch}'.padLeft(15, '0')}-'
      '${isReturn ? 'r' : 'i'}${'$id'.padLeft(10, '0')}-'
      '${'$part'.padLeft(6, '0')}';
}

/// قراءة المشتريات من مستنداتها بعد نطاق الفرع والفلاتر.
class PurchaseQueries {
  PurchaseQueries(this.sql, this.names);

  final SalesQueries sql;
  final SalesLookups names;

  AppDatabase get db => sql.db;

  static Future<PurchaseQueries> load(AppDatabase db) async {
    final sql = SalesQueries(db);
    return PurchaseQueries(sql, await SalesLookups.load(sql));
  }

  /// غير محذوفة ولا ملغاة.
  String get _live => 'inv.is_deleted = ${db.sqlBool(false)} '
      "AND inv.status NOT IN ('cancelled', 'voided')";

  Future<List<PurchaseDocument>> invoices(ReportQuery query) async {
    final period = query.period!;
    final rows = await sql.select(
      'SELECT inv.*, inv.id AS invoice_id, inv.invoice_date AS moment, '
      'COALESCE(inv.branch_id, w.branch_id) AS eff_branch '
      'FROM purchase_invoices inv '
      'LEFT JOIN warehouses w ON w.id = inv.warehouse_id '
      'WHERE $_live AND inv.invoice_date >= ? AND inv.invoice_date < ? '
      'ORDER BY inv.id',
      [db.dateVar(period.start), db.dateVar(period.endExclusive)],
    );
    return _matching(query, [
      for (final r in rows) PurchaseDocument(r, isReturn: false),
    ]);
  }

  /// المرتجعات من مستنداتها بتاريخ المرتجع؛ والملغى منها محذوف ناعماً.
  Future<List<PurchaseDocument>> returns(ReportQuery query) async {
    final period = query.period!;
    final rows = await sql.select(
      'SELECT r.id, r.original_invoice_id AS invoice_id, r.return_date AS moment, '
      'r.supplier_id, r.warehouse_id, r.cost_center_id, r.subtotal, r.tax, '
      'r.total, inv.invoice_number, inv.payment_method, inv.currency_id, '
      'inv.exchange_rate, COALESCE(r.branch_id, w.branch_id) AS eff_branch '
      'FROM purchase_returns r '
      'JOIN purchase_invoices inv ON inv.id = r.original_invoice_id '
      'LEFT JOIN warehouses w ON w.id = r.warehouse_id '
      'WHERE r.is_deleted = ${db.sqlBool(false)} '
      'AND r.return_date >= ? AND r.return_date < ? ORDER BY r.id',
      [db.dateVar(period.start), db.dateVar(period.endExclusive)],
    );
    return _matching(query, [
      for (final r in rows) PurchaseDocument(r, isReturn: true),
    ]);
  }

  Future<List<PurchaseDocument>> _matching(
    ReportQuery query,
    List<PurchaseDocument> documents,
  ) async {
    final centers = await costCenterTree(sql, query.ids('cost_center'));
    final base = names.baseCurrencyId;
    return [
      for (final d in documents)
        if (query.inBranchScope(d.branchId) &&
            query.accepts('warehouse', d.warehouseId) &&
            query.accepts('supplier', d.supplierId) &&
            query.accepts('payment_method', d.method) &&
            (centers == null || centers.contains(d.costCenterId)) &&
            query.accepts('currency', d.currencyId ?? base) &&
            (d.isReturn ||
                query.accepts('purchase_status', '${d.row['status']}')))
          d,
    ];
  }

  /// الخلايا المشتركة بين مستند الشراء وسطره.
  static Map<String, ReportCell> cells(PurchaseDocument d, SalesLookups names) =>
      {
        'date': ReportCell.day(d.date),
        'month': ReportCell.month(d.date),
        'document': ReportCell(d.number,
            key: '${d.isReturn ? 'r' : 'i'}${d.id}', id: d.invoiceId),
        'branch': names.branch(d.branchId),
        'warehouse': names.entity('warehouse', d.warehouseId),
        // المورد طرف من الجدول نفسه الذي تُقرأ منه أسماء العملاء.
        'supplier': names.entity('customer', d.supplierId),
      };
}

/// المراكز المطلوبة وكل ما تحتها؛ `null` حين لم تُطلب.
Future<Set<int>?> costCenterTree(SalesQueries sql, Set<int>? wanted) async {
  if (wanted == null) return null;
  final rows = await sql.select('SELECT id, parent_id FROM cost_centers');
  final out = {...wanted};
  var grew = true;
  while (grew) {
    grew = false;
    for (final r in rows) {
      if (out.contains(SalesQueries.intOf(r['parent_id'])) &&
          out.add(SalesQueries.intOf(r['id'])!)) {
        grew = true;
      }
    }
  }
  return out;
}
