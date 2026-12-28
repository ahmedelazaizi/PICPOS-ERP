// أداة الثوابت المالية (ت-1): القراءة من AppDatabase مفتوحة داخل اختبار، وفحصا C10 وC22 بدوال البرنامج نفسها.
import 'package:picpos_erp/data/database/database.dart';

import 'cert_db.dart';
import 'cert_sql.dart';

class DriftCertDb implements CertDb {
  DriftCertDb(this.db);
  final AppDatabase db;

  @override
  bool get isPostgres => db.isPostgres;
  @override
  String get label => isPostgres ? 'AppDatabase (PostgreSQL)' : 'AppDatabase (SQLite)';
  @override
  Future<List<Map<String, Object?>>> select(String sql) async =>
      [for (final r in await db.customSelect(sql).get()) r.data];

  /// مالك القاعدة هو الاختبار.
  @override
  Future<void> close() async {}
}

/// C10 من الشاشة: آخر رصيد في كشف الحساب (`getPartyStatement`) = رصيد البطاقة.
/// الكشف لا يعرض الرصيد الافتتاحي ولا فرق التقريب، فيُطرحان من البطاقة قبل المقارنة لا بسماحية.
Future<List<CertViolation>> statementViolations(AppDatabase db) async {
  final out = <CertViolation>[];
  final parties = await db.customSelect('''
SELECT p.id, p.name, p.balance,
       COALESCE((SELECT SUM(l.debit - l.credit) FROM journal_entry_lines l
                 JOIN journal_entries e ON e.id = l.entry_id
                 WHERE l.account_id = p.account_id AND e.reference_type = 'party_opening_balance'
                   AND ${posted()}), 0) AS opening,
       COALESCE((SELECT SUM(COALESCE(i.rounding_adjustment, 0)) FROM sales_invoices i
                 WHERE i.customer_id = p.id AND ${liveSale()}), 0) AS rounding,
       CASE WHEN p.is_supplier AND NOT p.is_customer THEN -1 ELSE 1 END AS sign
FROM parties p WHERE p.deleted_at IS NULL ORDER BY p.id''').get();
  for (final row in parties) {
    final p = row.data;
    double n(String c) => (p[c]! as num).toDouble();
    final statement = await db.getPartyStatement(p['id']! as int);
    final closing = statement.isEmpty ? 0.0 : statement.last.balance;
    final shown = n('balance') - n('sign') * n('opening') + n('rounding');
    if ((shown - closing).abs() >= 0.0005) {
      out.add(CertViolation('C10s', 'كشف الحساب لا ينتهي برصيد البطاقة',
          {'k': 'party=${p['id']}', 'name': p['name'], 'card': shown, 'statement': closing}));
    }
  }
  return out;
}

/// C22 من الشاشة: صافي تقرير المبيعات (`getSalesAnalytics`) = المبيعات − المردودات − الخصم في الأستاذ.
Future<List<CertViolation>> salesReportViolations(AppDatabase db, DateTime from, DateTime to) async {
  final report = await db.getSalesAnalytics(from, to);
  final start = DateTime(from.year, from.month, from.day).millisecondsSinceEpoch ~/ 1000;
  final end = DateTime(to.year, to.month, to.day + 1).millisecondsSinceEpoch ~/ 1000;
  final row = await db.customSelect('''
SELECT COALESCE(SUM(l.credit - l.debit), 0) AS v
FROM journal_entry_lines l
JOIN journal_entries e ON e.id = l.entry_id
WHERE ${posted()} AND COALESCE(e.reference_type, '') <> 'fiscal_close'
  AND e.entry_date >= $start AND e.entry_date < $end
  AND l.account_id IN (${account('sales')}, ${account('sales_return')}, ${account('sales_discount')})''').getSingle();
  final ledger = (row.data['v']! as num).toDouble();
  return [
    if ((report.totalNetRevenue - ledger).abs() >= 0.0005)
      CertViolation('C22s', 'صافي تقرير المبيعات لا يساوي الأستاذ',
          {'k': 'report', 'report': report.totalNetRevenue, 'ledger': ledger}),
  ];
}
