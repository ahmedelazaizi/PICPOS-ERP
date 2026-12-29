import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

/// محاولات الإرسال المسجَّلة بفاتورتها. الفرع فرع الفاتورة ثم مستودعها.
class EInvoiceSubmissionsSource implements ReportSource {
  EInvoiceSubmissionsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'einvoice_submissions'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final period = query.period!;
    final rows = await SalesQueries(db).select(
        'SELECT s.id, s.platform, s.status, s.error_message, s.created_at, '
        'inv.id AS invoice_id, inv.invoice_number, '
        'COALESCE(inv.branch_id, w.branch_id) AS branch_id '
        'FROM e_invoice_submissions s '
        'LEFT JOIN sales_invoices inv ON inv.id = s.sale_id '
        'LEFT JOIN warehouses w ON w.id = inv.warehouse_id '
        'WHERE s.deleted_at IS NULL AND s.created_at >= ? '
        'AND s.created_at < ? ORDER BY s.created_at, s.id',
        [db.dateVar(period.start), db.dateVar(period.endExclusive)]);
    return [
      for (final (i, r) in rows.indexed)
        if (query.inBranchScope(SalesQueries.intOf(r['branch_id'])) &&
            query.accepts('submission_status', r['status']))
          ReportFact(order: sequence(i), cells: {
            'date_time':
                ReportCell(SalesQueries.momentOf(r['created_at'])),
            'document': ReportCell('${r['invoice_number'] ?? ''}',
                id: SalesQueries.intOf(r['invoice_id'])),
            'platform': textCell('${r['platform']}'),
            'status': SalesLookups.choice(
                'submission_status', '${r['status']}'),
            'error': textCell('${r['error_message'] ?? ''}'),
          })
            ..distinct['submissions_count'] = SalesQueries.intOf(r['id'])!,
    ];
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
