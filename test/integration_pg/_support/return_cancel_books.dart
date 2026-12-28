// قراءة الدفاتر بالفلس قبل المرتجع وبعد إلغائه، مشتركة بين اختبارات الإلغاء.
import 'package:picpos_erp/core/utils/financial_utils.dart';

import '../../pg_e2e/pg_world.dart';
import '../../support/cert/cert_drift_db.dart';

/// كلُّ ما يجب أن يرجع: كلُّ حساب، وكمية كلِّ صنف ومتوسطُه وقيمة حركاته، والخزائن
/// والأطراف. ما لم يكن موجوداً يغيب عن الخريطة ويُقرأ صفراً.
Future<Map<String, int>> returnCancelBooks(DriftCertDb cert) async {
  Future<Map<String, int>> minor(String sql) async => {
        for (final r in await cert.select(sql))
          '${r['k']}': FinancialUtils.toMinorUnits((r['v']! as num).toDouble()),
      };
  return {
    ...await minor("SELECT 'account ' || a.code AS k, SUM(l.debit - l.credit) AS v "
        'FROM journal_entry_lines l JOIN journal_entries e ON e.id = l.entry_id '
        'JOIN accounts a ON a.id = l.account_id '
        'WHERE e.is_posted AND NOT e.is_deleted GROUP BY a.code '
        'HAVING ABS(SUM(l.debit - l.credit)) > 0.0001'),
    ...await minor("SELECT 'shelf ' || product_id AS k, quantity AS v FROM inventory_balances"),
    ...await minor("SELECT 'average ' || product_id AS k, average_cost AS v FROM inventory_balances"),
    ...await minor("SELECT 'stock ' || id AS k, current_stock AS v FROM products"),
    ...await minor("SELECT 'cost ' || id AS k, cost_price AS v FROM products"),
    ...await minor("SELECT 'movements ' || product_id AS k, SUM(quantity * unit_cost) AS v "
        'FROM stock_movements WHERE deleted_at IS NULL GROUP BY product_id'),
    ...await minor("SELECT 'safe ' || id AS k, balance AS v FROM safes"),
    ...await minor("SELECT 'party ' || id AS k, balance AS v FROM parties"),
  };
}

const _tables = [
  'journal_entries', 'journal_entry_lines', 'stock_movements', 'safe_transactions', 'activity_logs', 'sync_outbox',
];

/// عدد صفوف كل جدول يكتبه الإلغاء، ومعها الطابور.
Future<Map<String, int>> returnCancelRowCounts(DriftCertDb cert) async => {
      for (final t in _tables)
        t: ((await cert.select('SELECT COUNT(*) AS n FROM $t')).single['n']! as num).toInt(),
    };

const _dated = {
  'journal_entries': ['entry_date', 'created_at'],
  'stock_movements': ['created_at'],
  'safe_transactions': ['created_at'],
  'sales_invoices': ['invoice_date', 'created_at'],
};

Future<Map<String, int>> returnCancelMaxIds(DriftCertDb cert) async => {
      for (final t in _dated.keys)
        t: ((await cert.select('SELECT COALESCE(MAX(id), 0) AS n FROM $t')).single['n']! as num).toInt(),
    };

/// يؤرّخ ما كُتب بعد [since] قبل [seconds]: مرتجع وقع في فترة سابقة.
Future<void> returnCancelAge(AppDatabase db, Map<String, int> since, int seconds) async {
  for (final MapEntry(key: table, value: columns) in _dated.entries) {
    await db.customStatement('UPDATE $table SET ${[for (final c in columns) '$c = $c - $seconds'].join(', ')} '
        'WHERE id > ${since[table]}');
  }
}