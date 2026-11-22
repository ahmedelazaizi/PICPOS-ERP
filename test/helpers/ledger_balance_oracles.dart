// مراجع مستقلة لتعريف «رصيد الحساب» (القيود المحتسَبة: is_posted = 1 AND is_deleted = 0).
// تُستعمل في اختبارات تكافؤ صيغة الجمع السريعة (أ٢) مع الصيغة القديمة الحرفية.
import 'package:drift/drift.dart';
import 'package:picpos_erp/data/database/database.dart';

/// الصيغة القديمة **حرفياً** (كما كانت في createJournalEntry قبل أ٢): ربط داخلي مع journal_entries.
Future<Map<int, double>> legacyLedgerSum(AppDatabase db, Set<int> ids) async {
  final ph = ids.map((_) => '?').join(', ');
  final rows = await db.customSelect(
    'SELECT jel.account_id, '
    'COALESCE(SUM(jel.debit), 0.0) - COALESCE(SUM(jel.credit), 0.0) '
    '  AS computed_balance '
    'FROM journal_entry_lines jel '
    'INNER JOIN journal_entries je ON je.id = jel.entry_id '
    'WHERE jel.account_id IN ($ph) AND je.is_posted = 1 AND je.is_deleted = 0 '
    'GROUP BY jel.account_id',
    variables: ids.map((i) => Variable.withInt(i)).toList(),
  ).get();
  return {
    for (final r in rows)
      r.read<int>('account_id'): r.read<double>('computed_balance'),
  };
}

/// جمع مستقل بالكامل في Dart بوحدات صغرى صحيحة (1/1000) من الصفوف الخام، بلا SUM في SQL.
Future<Map<int, int>> independentMilliSums(AppDatabase db) async {
  final rows = await db.customSelect(
    'SELECT jel.account_id AS a, jel.debit AS d, jel.credit AS c, '
    'je.is_posted AS p, je.is_deleted AS x '
    'FROM journal_entry_lines jel '
    'INNER JOIN journal_entries je ON je.id = jel.entry_id',
  ).get();
  final out = <int, int>{};
  for (final r in rows) {
    final p = r.data['p'];
    final x = r.data['x'];
    if (p != 1 || x != 0) continue;
    final a = r.data['a'] as int;
    final d = (r.data['d'] as num).toDouble();
    final c = (r.data['c'] as num).toDouble();
    out[a] = (out[a] ?? 0) + (d * 1000).round() - (c * 1000).round();
  }
  return out;
}

int milli(double v) => (v * 1000).round();

/// يقارن عند 3 خانات: القديمة، والجديدة (ledgerBalancesFor)، والمستقلة، والمخزَّنة (إن [checkStored]).
/// يعيد أكبر فرق مطلق (بالقيمة) بين الجديدة والقديمة، ويفشل (يرمي) عند أي اختلاف عند 3 خانات.
Future<double> compareAllAccounts(AppDatabase db, {bool checkStored = true, String ctx = ''}) async {
  final accs = await db.select(db.accounts).get();
  final ids = {for (final a in accs) a.id};
  final legacy = await legacyLedgerSum(db, ids);
  final fast = await db.ledgerBalancesFor(ids);
  final indep = await independentMilliSums(db);
  var maxDiff = 0.0;
  for (final a in accs) {
    final l = legacy[a.id] ?? 0.0;
    final f = fast[a.id] ?? 0.0;
    final i = indep[a.id] ?? 0;
    final d = (l - f).abs();
    if (d > maxDiff) maxDiff = d;
    if (milli(l) != milli(f) || milli(l) != i || (checkStored && milli(a.balance) != i)) {
      throw StateError('$ctx account ${a.id} (${a.code}): legacy=$l fast=$f independent(milli)=$i stored=${a.balance}');
    }
  }
  return maxDiff;
}
