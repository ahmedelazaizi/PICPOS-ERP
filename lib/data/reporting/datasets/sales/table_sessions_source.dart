import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import 'sales_book.dart';
import 'sales_lookups.dart';
import 'sales_queries.dart';

/// جلسات الطاولات بقواعد تقرير الطاولات القائم: الملغاة خارج، والمدموجة لا
/// تُعدّ وضيوفها لمضيفها، والإيراد والمدة للمغلقة وحدها.
class TableSessionsSource implements ReportSource {
  TableSessionsSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'table_sessions'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final queries = SalesQueries(db);
    final lookups = await SalesLookups.load(queries);
    final period = query.period!;
    final orders = await db.getTableOrdersForReport(
      from: period.start,
      to: period.endExclusive.subtract(const Duration(seconds: 1)),
      branchIds: query.ids('branch'),
      allowedBranchIds: query.allowedBranchIds,
    );
    final ids = [for (final o in orders) o.id];
    final users = {
      for (final r in await queries.selectByIds(
          'SELECT id, user_id FROM table_orders WHERE id IN (?*)', ids))
        SalesQueries.intOf(r['id'])!: SalesQueries.intOf(r['user_id']),
    };
    final branches = {
      for (final r in await queries.selectByIds(
          'SELECT p.table_order_id AS id, '
          'COALESCE(inv.branch_id, w.branch_id) AS branch '
          'FROM table_order_payments p '
          'JOIN sales_invoices inv ON inv.id = p.invoice_id '
          'LEFT JOIN warehouses w ON w.id = inv.warehouse_id '
          'WHERE p.table_order_id IN (?*) ORDER BY p.id',
          ids))
        SalesQueries.intOf(r['id'])!: SalesQueries.intOf(r['branch']),
    };
    final sections = {
      for (final r in await queries
          .select('SELECT id, section_id FROM restaurant_tables'))
        SalesQueries.intOf(r['id'])!: SalesQueries.intOf(r['section_id']),
    };

    // الدمج قد يتسلسل: الضيوف على آخر السلسلة.
    final byId = {for (final o in orders) o.id: o};
    final folded = <int, int>{};
    for (final o in orders) {
      if (o.isCountedVisit) continue;
      var current = o;
      final seen = {o.id};
      while (current.mergedToId != null) {
        final next = byId[current.mergedToId];
        if (next == null || !seen.add(next.id)) break;
        current = next;
      }
      if (current.isCountedVisit) {
        folded[current.id] = (folded[current.id] ?? 0) + o.guestCount;
      }
    }

    return [
      for (final o in orders)
        if (o.isCountedVisit &&
            query.accepts('table', o.tableId) &&
            query.accepts('table_section', sections[o.tableId]) &&
            query.accepts('user', users[o.id]))
          ReportFact(
            order: '${'${o.openedAt.millisecondsSinceEpoch}'.padLeft(15, '0')}-'
                '${'${o.id}'.padLeft(10, '0')}',
            cells: {
              'date': ReportCell.day(o.openedAt),
              'table': lookups.entity('table', o.tableId),
              'table_section':
                  lookups.entity('table_section', sections[o.tableId]),
              'branch': lookups.branch(branches[o.id]),
              'user': lookups.entity('user', users[o.id]),
            },
            sums: {
              'guests': o.guestCount + (folded[o.id] ?? 0),
              if (o.isSettledVisit) ...{
                'table_revenue': minorOf(o.total) - minorOf(o.discount),
                'table_discount': minorOf(o.discount),
                'sitting_minutes': scaled(
                    o.closedAt!.difference(o.openedAt).inMilliseconds /
                        Duration.millisecondsPerMinute),
              },
            },
            distinct: {
              'table_orders_count': o.id,
              if (o.isSettledVisit) 'closed_sessions': o.id,
            },
          ),
    ];
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
