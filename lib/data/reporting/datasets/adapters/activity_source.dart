import '../../../../core/i18n/tr.dart';
import '../../../../core/utils/date_utils.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

const _logins = {'login', 'logout', 'session_issued'};
const _edits = {'edit_purchase', 'update_sale_payment'};
const _prints = {
  'print', 'print_invoice', 'print_purchase_invoice', 'print_return', //
  'print_report', 'table_print_bill', 'offer_print',
};
const _voids = {
  'void', 'cancel_return', 'cancel_purchase_return', //
  'journal_entry_reversed', 'sales_return_reversed',
};

bool _ofKind(String kind, String action) => switch (kind) {
      'login' => _logins.contains(action),
      'edit' => _edits.contains(action),
      'print' => _prints.contains(action),
      _ => _voids.contains(action) ||
          action.startsWith('delete_') ||
          action.endsWith('_delete'),
    };

/// ما ليس هنا يظهر برمزه المخزَّن.
String activityActionLabel(String action) => switch (action) {
      'login' => tr('تسجيل دخول'),
      'logout' => tr('تسجيل خروج'),
      'edit_purchase' => tr('تعديل فاتورة شراء'),
      'print_invoice' => tr('طباعة فاتورة'),
      'print_purchase_invoice' => tr('طباعة فاتورة مشتريات'),
      'print_return' => tr('طباعة إيصال مرتجع'),
      'print_report' => tr('طباعة تقرير'),
      'table_print_bill' => tr('طباعة فاتورة طاولة'),
      'delete_sale' => tr('حذف فاتورة بيع'),
      'delete_purchase' => tr('حذف فاتورة شراء'),
      _ => action,
    };

/// سجل النشاط من استعلامه القائم.
class ActivityLogSource implements ReportSource {
  ActivityLogSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'activity_log'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final period = query.period!;
    final kind = query.filters['activity_kind'] as String?;
    final logs = [
      for (final l in await db.getActivityLogs(
          limit: 1 << 30,
          fromDate: period.start,
          toDate: DateUtils.endOfDay(period.to)))
        if (query.inBranchScope(l.branchId) &&
            query.accepts('user', l.userId) &&
            query.accepts('action', l.action) &&
            (kind == null || _ofKind(kind, l.action)))
          l,
    ];
    final sql = SalesQueries(db);
    final names = await SalesLookups.load(sql);
    final roles = {
      for (final r in await sql.select('SELECT u.id, r.name FROM users u '
          'JOIN roles r ON r.id = u.role_id'))
        SalesQueries.intOf(r['id'])!: '${r['name']}',
    };
    Future<Map<int, String>> numbers(String table, Set<String> types) =>
        namesById(sql, table, 'invoice_number', [
          for (final l in logs)
            if (types.contains(l.entityType)) ?l.entityId,
        ]);
    const saleTypes = {'invoice', 'sale', 'sales_invoice'};
    const purchaseTypes = {'purchase', 'purchase_invoice'};
    final sales = await numbers('sales_invoices', saleTypes);
    final purchases = await numbers('purchase_invoices', purchaseTypes);

    String document(ActivityLog l) {
      final id = l.entityId;
      if (id == null) return '';
      if (saleTypes.contains(l.entityType)) return sales[id] ?? '$id';
      if (purchaseTypes.contains(l.entityType)) return purchases[id] ?? '$id';
      return '$id';
    }

    return [
      for (final l in logs)
        ReportFact(order: sequence(l.id), cells: {
          'date_time': ReportCell(l.createdAt),
          'action': ReportCell(activityActionLabel(l.action), key: l.action),
          'document': ReportCell(document(l),
              key: '${l.entityType}:${l.entityId}', id: l.entityId),
          'details': textCell(l.description),
          'user': ReportCell(l.userName,
              key: l.userId ?? l.userName, id: l.userId),
          'user_role': textCell(roles[l.userId]),
          'branch': names.branch(l.branchId),
        })
          ..distinct['operations_count'] = l.id,
    ];
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
