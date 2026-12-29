import '../../../database/database.dart';
import '../../engine/report_source.dart';
import 'sales_book.dart';
import 'sales_lookups.dart';
import 'sales_queries.dart';
import 'sales_returns.dart';

/// مستندات فترة واحدة بعد نطاق الفرع والفلاتر.
class SalesLoader {
  SalesLoader(this.db);

  final AppDatabase db;

  Future<({List<SaleDocument> documents, SalesLookups lookups})> load(
    ReportQuery query, {
    bool returns = true,
    bool returnLines = false,
  }) async {
    final queries = SalesQueries(db);
    final lookups = await SalesLookups.load(queries);
    final period = query.period!;
    final kind = query.values('document_kind');
    final documents = [
      if (kind == null || kind.contains('invoice'))
        ...await queries.invoicesBetween(period.start, period.endExclusive),
      if (returns && (kind == null || kind.contains('return')))
        ...await SalesReturns(queries).between(
            period.start, period.endExclusive,
            withLines: returnLines),
    ];
    await _assignShifts(queries, documents);
    final costCenters = await _costCenters(queries, query.ids('cost_center'));
    return (
      documents: [
        for (final d in documents)
          if (_matches(query, lookups, d, costCenters)) d,
      ],
      lookups: lookups,
    );
  }

  static bool _matches(
    ReportQuery query,
    SalesLookups lookups,
    SaleDocument d,
    Set<int>? costCenters,
  ) =>
      query.inBranchScope(d.branchId) &&
      query.accepts('warehouse', d.warehouseId) &&
      (costCenters == null || costCenters.contains(d.costCenterId)) &&
      query.accepts('customer', d.customerId) &&
      query.accepts('rep', d.repId) &&
      // كما يعرضها عمود الطريقة: الدفع المتعدد مستند واحد تحت «متعدد»، وتوزيعه
      // على طرقه في «المبيعات حسب الدفع» وحده.
      query.accepts('payment_method', d.paymentMethod) &&
      query.accepts('sale_type', d.saleType) &&
      query.accepts('shift', d.shiftId) &&
      query.accepts('user', d.userId) &&
      query.accepts('sales_status', d.status) &&
      query.accepts('currency', d.currencyId ?? lookups.baseCurrencyId) &&
      query.accepts('sale_channel', d.isDelivery ? 'delivery' : 'local') &&
      query.accepts('delivery_status', d.deliveryStatus) &&
      query.accepts('delivery_company', d.deliveryCompanyId) &&
      query.accepts('courier', d.courierId);

  /// المراكز المطلوبة وكل ما تحتها.
  Future<Set<int>?> _costCenters(SalesQueries queries, Set<int>? wanted) async {
    if (wanted == null) return null;
    final rows = await queries.select('SELECT id, parent_id FROM cost_centers');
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

  /// لا عمود وردية على الفاتورة: وردية مستخدمها التي كانت مفتوحة وقتها.
  Future<void> _assignShifts(
    SalesQueries queries,
    List<SaleDocument> documents,
  ) async {
    if (documents.isEmpty) return;
    final shifts = <int, List<({int id, DateTime from, DateTime? to})>>{};
    for (final r in await queries.select(
        'SELECT id, user_id, start_time, end_time FROM shifts ORDER BY id')) {
      shifts.putIfAbsent(SalesQueries.intOf(r['user_id'])!, () => []).add((
        id: SalesQueries.intOf(r['id'])!,
        from: SalesQueries.momentOf(r['start_time']),
        to: r['end_time'] == null
            ? null
            : SalesQueries.momentOf(r['end_time']),
      ));
    }
    for (final d in documents) {
      for (final s in shifts[d.userId] ??
          const <({int id, DateTime from, DateTime? to})>[]) {
        if (!d.date.isBefore(s.from) &&
            (s.to == null || !d.date.isAfter(s.to!))) {
          d.shiftId = s.id;
        }
      }
    }
  }
}
