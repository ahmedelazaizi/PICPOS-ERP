import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../parties/party_ledger.dart';
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'adapter_common.dart';

/// كشف الحساب من دفتر الأستاذ القائم، ونتيجة كل مركز تكلفة من قائمة الدخل
/// مفلترةً به.
class JournalLinesSource implements ReportSource {
  JournalLinesSource(this.db);

  final AppDatabase db;

  /// الدفتر القائم يقتطع عند ألف سطر؛ التقرير يقرأ الفترة كلها.
  static const int _allLines = 1 << 30;

  @override
  Set<String> get datasetIds => const {'journal_lines'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) =>
      query.definition.id == 'cost_center_profit'
          ? _centers(query)
          : _statement(query);

  Future<List<ReportFact>> _statement(ReportQuery query) async {
    // الدفتر القائم يعدّ النطاق الفارغ «بلا قيد».
    if (query.branchIds?.isEmpty ?? false) return const [];
    final range = screenRange(query);
    final branches = query.ids('branch');
    final branch = branches?.length == 1 ? branches!.single : null;
    final rows = await db.getAccountLedger(
        singleId(query, 'account')!, range.from, range.to,
        costCenterId: singleId(query, 'cost_center'),
        branchId: branch,
        allowedBranchIds:
            branch == null ? query.branchIds : query.allowedBranchIds,
        limit: _allLines);

    final sql = SalesQueries(db);
    final names = await SalesLookups.load(sql);
    final entries = {
      for (final r in await sql.selectByIds(
          'SELECT id, branch_id, reference_type, reference_id '
          'FROM journal_entries WHERE id IN (?*)',
          [for (final r in rows) ?r['entry_id'] as int?]))
        SalesQueries.intOf(r['id'])!: r,
    };
    final documents = await _documentNumbers(sql, entries.values);

    return [
      for (final (i, r) in rows.indexed)
        _line(names, entries[r['entry_id']], documents, i, r, range.from),
    ];
  }

  static ReportFact _line(
    SalesLookups names,
    Map<String, dynamic>? entry,
    Map<String, String> documents,
    int index,
    Map<String, dynamic> row,
    DateTime start,
  ) {
    final opening = row['is_opening'] == true;
    final moment = opening ? start : row['entry_date'] as DateTime;
    return ReportFact(order: sequence(index), cells: {
      // جزء الثانية يحفظ ترتيب الدفتر، فيتسق الرصيد الجاري.
      'date': ReportCell(moment.add(Duration(microseconds: index)),
          key: ReportCell.day(moment).key),
      'entry': ReportCell(opening ? '' : row['entry_number'],
          key: sequence(index), id: row['entry_id'] as int?),
      'document': textCell(documents[
              '${entry?['reference_type']}:${entry?['reference_id']}'] ??
          ''),
      'description': textCell('${row['description'] ?? ''}'),
      'branch': names.branch(SalesQueries.intOf(entry?['branch_id'])),
    }, sums: {
      'debit': minorOf(row['debit']),
      'credit': minorOf(row['credit']),
      'account_balance_after': minorOf(row['balance']),
    });
  }

  /// رقم مستند القيد حين يكون فاتورة بيع أو شراء أو ورقة تجارية.
  static Future<Map<String, String>> _documentNumbers(
    SalesQueries sql,
    Iterable<Map<String, dynamic>> entries,
  ) async {
    final out = <String, String>{};
    for (final (table, column, matches)
        in <(String, String, bool Function(String))>[
      ('sales_invoices', 'invoice_number', kSaleEntryTypes.contains),
      ('purchase_invoices', 'invoice_number', isPurchaseEntryType),
      ('commercial_papers', 'paper_number', (t) => t == 'commercial_paper'),
    ]) {
      final wanted = [
        for (final e in entries)
          if (matches('${e['reference_type']}') && e['reference_id'] != null) e,
      ];
      final numbers = await namesById(sql, table, column,
          [for (final e in wanted) SalesQueries.intOf(e['reference_id'])!]);
      for (final e in wanted) {
        final number = numbers[SalesQueries.intOf(e['reference_id'])];
        if (number != null) {
          out['${e['reference_type']}:${e['reference_id']}'] = number;
        }
      }
    }
    return out;
  }

  /// المركز يشمل أبناءه كما في فلتر القوائم، فبلا فلتر تُعرض المراكز العليا
  /// وحدها كي لا يُعدّ مبلغ مرتين.
  Future<List<ReportFact>> _centers(ReportQuery query) async {
    final range = screenRange(query);
    final sql = SalesQueries(db);
    final centers = {
      for (final r in await sql
          .select('SELECT id, name, parent_id FROM cost_centers ORDER BY id'))
        SalesQueries.intOf(r['id'])!: r,
    };
    final wanted = query.ids('cost_center');
    bool covered(int id) {
      var parent = SalesQueries.intOf(centers[id]?['parent_id']);
      for (var depth = 0; parent != null && depth < centers.length; depth++) {
        if (wanted == null || wanted.contains(parent)) return true;
        parent = SalesQueries.intOf(centers[parent]?['parent_id']);
      }
      return false;
    }

    final facts = <ReportFact>[];
    for (final MapEntry(key: id, value: center) in centers.entries) {
      if (wanted != null && !wanted.contains(id)) continue;
      if (covered(id)) continue;
      final pl = await db.getIncomeStatement(range.from, range.to,
          costCenterId: id,
          branchIds: query.ids('branch')?.toList(),
          allowedBranchIds: query.allowedBranchIds);
      final revenue =
          minorOf(pl['totalRevenue']) + minorOf(pl['otherIncome']);
      final result = minorOf(pl['netProfit']);
      final expense = revenue - result;
      if (revenue == 0 && expense == 0) continue;
      facts.add(ReportFact(order: sequence(id), cells: {
        'cost_center': ReportCell(center['name'], key: id, id: id),
      }, sums: {
        'center_revenue': revenue,
        'center_expense': expense,
        'center_result': result,
      }));
    }
    return facts;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
