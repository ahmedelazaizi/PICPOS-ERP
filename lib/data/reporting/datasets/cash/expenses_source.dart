import '../../../../core/constants/payment_methods.dart';
import '../../../database/database.dart';
import '../../engine/report_fact.dart';
import '../../engine/report_source.dart';
import '../purchases/purchase_queries.dart' show costCenterTree;
import '../sales/sales_book.dart';
import '../sales/sales_lookups.dart';
import '../sales/sales_queries.dart';
import 'cash_book.dart';

typedef _Posted = ({int amount, int? branchId, int? centerId});

typedef _Expense = ({
  String key,
  int id,
  DateTime date,
  String number,
  ReportCell category,
  int? categoryId,
  String method,
  int? branchId,
  int? userId,
  int? centerId,
  String? description,
  int amount,
});

/// المصروفات من مستنداتها: المصروفات التشغيلية، وسندات الصرف التي يدين
/// قيدها حساب مصروف، وعكسها بتاريخ العكس سالباً.
class ExpensesSource implements ReportSource {
  ExpensesSource(this.db);

  final AppDatabase db;

  @override
  Set<String> get datasetIds => const {'expenses'};

  @override
  Future<List<ReportFact>> load(ReportQuery query) async {
    final book = await CashBook.load(db, query);
    final centers = await costCenterTree(book.sql, query.ids('cost_center'));
    final rows = [
      ...await _operational(book, query),
      ...await _vouchers(book, query),
    ];
    return [
      for (final e in rows)
        if (query.inBranchScope(e.branchId) &&
            query.accepts('expense_category', e.categoryId) &&
            query.accepts('user', e.userId) &&
            query.accepts('payment_method', e.method) &&
            (centers == null || centers.contains(e.centerId)))
          _fact(e, book.names),
    ];
  }

  Future<List<_Expense>> _operational(CashBook book, ReportQuery query) async {
    final period = query.period!;
    final rows = await book.sql.select(
      'SELECT e.*, c.name AS category_name FROM op_expenses e '
      'JOIN op_expense_categories c ON c.id = e.category_id '
      'WHERE e.deleted_at IS NULL AND e.expense_date >= ? '
      'AND e.expense_date < ? ORDER BY e.id',
      [db.dateVar(period.start), db.dateVar(period.endExclusive)],
    );
    final ids = [for (final r in rows) SalesQueries.intOf(r['id'])!];
    // طريقة الدفع ومركز التكلفة لا يحفظهما مسار التسجيل على المصروف نفسه:
    // يُقرآن من سند صندوقه وقيده.
    final paidFrom = <int, String>{
      for (final r in await book.sql.selectByIds(
          'SELECT reference_id, safe_id FROM safe_transactions '
          "WHERE reference_type = 'op_expense' AND reference_id IN (?*)",
          ids))
        SalesQueries.intOf(r['reference_id'])!:
            book.safes[SalesQueries.intOf(r['safe_id'])]?.kind ?? 'cash',
    };
    final posted = await _expenseEntries(book, 'op_expense', ids);
    return [
      for (final r in rows)
        (
          key: 'e${r['id']}',
          id: SalesQueries.intOf(r['id'])!,
          date: SalesQueries.momentOf(r['expense_date']),
          number: '${r['reference'] ?? '#${r['id']}'}',
          category: ReportCell('${r['category_name']}',
              key: 'c${r['category_id']}',
              id: SalesQueries.intOf(r['category_id'])),
          categoryId: SalesQueries.intOf(r['category_id']),
          method: PaymentMethods.canonical(
              paidFrom[SalesQueries.intOf(r['id'])] ??
                  (posted.containsKey(SalesQueries.intOf(r['id']))
                      ? 'bank'
                      : r['payment_method'] as String?)),
          branchId: SalesQueries.intOf(r['branch_id']),
          userId: SalesQueries.intOf(r['user_id']),
          centerId: SalesQueries.intOf(r['cost_center_id']) ??
              posted[SalesQueries.intOf(r['id'])]?.centerId,
          description: r['notes'] as String?,
          amount: minorOf(r['amount']),
        ),
    ];
  }

  /// مدين حسابات المصروف في قيود نوع واحد، بمعرّف مرجعها.
  static Future<Map<int, _Posted>> _expenseEntries(
    CashBook book,
    String type,
    List<int> ids,
  ) async {
    final db = book.db;
    final out = <int, _Posted>{};
    for (final r in await book.sql.selectByIds(
        'SELECT e.reference_id, l.debit, l.credit, l.cost_center_id, '
        'COALESCE(l.branch_id, e.branch_id) AS eff_branch '
        'FROM journal_entries e '
        'JOIN journal_entry_lines l ON l.entry_id = e.id '
        'JOIN accounts a ON a.id = l.account_id '
        'WHERE e.is_posted = ${db.sqlBool(true)} '
        'AND e.is_deleted = ${db.sqlBool(false)} '
        "AND a.account_type = 'expense' AND e.reference_type = '$type' "
        'AND e.reference_id IN (?*) ORDER BY l.id',
        ids)) {
      final id = SalesQueries.intOf(r['reference_id'])!;
      final known = out[id];
      out[id] = (
        amount:
            (known?.amount ?? 0) + minorOf(r['debit']) - minorOf(r['credit']),
        branchId: SalesQueries.intOf(r['eff_branch']),
        centerId:
            known?.centerId ?? SalesQueries.intOf(r['cost_center_id']),
      );
    }
    return out;
  }

  /// سند الصرف مصروف حين يدين قيده حساب مصروف؛ والمبلغ والفرع من القيد.
  Future<List<_Expense>> _vouchers(CashBook book, ReportQuery query) async {
    final period = query.period!;
    final rows = [
      for (final r in await book.since(period.start))
        if (SalesQueries.momentOf(r['created_at'])
                .isBefore(period.endExclusive) &&
            (r['transaction_type'] == 'payment' ||
                r['category'] == kExpenseReversalCategory))
          r,
    ];
    // العكس يحمل معرّف السند الأصلي.
    int voucherOf(Map<String, dynamic> r) => SalesQueries.intOf(
        r['category'] == kExpenseReversalCategory
            ? r['reference_id']
            : r['id'])!;
    final posted = await _expenseEntries(
        book, 'payment_voucher', [for (final r in rows) voucherOf(r)]);
    final originals = {
      for (final r in await book.sql.selectByIds(
          'SELECT id, category FROM safe_transactions WHERE id IN (?*)',
          posted.keys))
        SalesQueries.intOf(r['id'])!: '${r['category']}',
    };
    final out = <_Expense>[];
    for (final r in rows) {
      final entry = posted[voucherOf(r)];
      if (entry == null) continue;
      final reversal = r['category'] == kExpenseReversalCategory;
      final safe = book.safes[SalesQueries.intOf(r['safe_id'])];
      final category = originals[voucherOf(r)] ?? '${r['category']}';
      out.add((
        key: 'v${r['id']}',
        id: SalesQueries.intOf(r['id'])!,
        date: SalesQueries.momentOf(r['created_at']),
        number: '${r['voucher_number']}',
        category: ReportCell(category, key: 'v$category'),
        categoryId: null,
        method: PaymentMethods.canonical(safe?.kind),
        branchId: entry.branchId,
        userId: SalesQueries.intOf(r['user_id']),
        centerId:
            entry.centerId ?? SalesQueries.intOf(r['cost_center_id']),
        description: r['description'] as String?,
        amount: (reversal ? -1 : 1) * entry.amount,
      ));
    }
    return out;
  }

  static ReportFact _fact(_Expense e, SalesLookups names) {
    final fact = ReportFact(order: e.key.padLeft(12, '0'), cells: {
      'date': ReportCell.day(e.date),
      'month': ReportCell.month(e.date),
      'document': ReportCell(e.number, key: e.key, id: e.id),
      'expense_category': e.category,
      'payment_method': SalesLookups.paymentMethod(e.method),
      'branch': names.branch(e.branchId),
      'user': names.entity('user', e.userId),
      'cost_center': names.entity('cost_center', e.centerId),
      'description': ReportCell(e.description),
    }, sums: {
      'expenses_amount': e.amount,
    });
    if (e.amount > 0) fact.distinct['expenses_count'] = e.key;
    return fact;
  }

  @override
  void decorate(ReportQuery query, List<ReportGroup> groups) {}
}
