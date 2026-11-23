// مسبار قراءة فقط (DEFECT-107): خطط تنفيذ وأزمنة استعلامات الإقلاع المرشّحة على نسخة معزولة.
//   $env:QA_SQLCIPHER_KEY='raw:<hex>'; powershell tool\qa\with_sqlcipher.ps1 dart run tool/perf/startup_query_probe.dart --db <copy> [--run]
// بلا --run: عدّادات + فهارس + EXPLAIN QUERY PLAN فقط (لا تنفيذ). المفتاح لا يُطبع.
// ignore_for_file: avoid_print
import 'dart:io';

import '../owner_db/owner_db_key.dart';

Future<void> main(List<String> args) async {
  final dbPath = args[args.indexOf('--db') + 1];
  final run = args.contains('--run');
  final f = File(dbPath);
  requireLabPath(f);
  final cands = await resolveKeyCandidates(Platform.environment['QA_SQLCIPHER_KEY'], f);
  final db = await openOwnerDb(f, cands);
  Future<void> plan(String name, String sql) async {
    final rows = await db.select('EXPLAIN QUERY PLAN $sql');
    print('--- PLAN $name');
    for (final r in rows) {
      print('   ${r['detail']}');
    }
    if (run) {
      final w = Stopwatch()..start();
      final res = await db.select(sql);
      print('   RUN $name: ${w.elapsedMilliseconds}ms rows=${res.length}');
    }
  }

  for (final t in [
    'sales_invoices',
    'purchase_invoices',
    'journal_entries',
    'journal_entry_lines',
    'stock_movements',
    'activity_logs',
    'parties',
    'accounts',
    'products',
  ]) {
    final r = await db.select('SELECT count(*) AS c FROM $t');
    print('rows $t = ${r.first['c']}');
  }
  for (final t in ['journal_entries', 'journal_entry_lines', 'sales_invoices', 'stock_movements', 'activity_logs']) {
    final r = await db.select("SELECT name, sql FROM sqlite_master WHERE type='index' AND tbl_name='$t'");
    print('indexes $t:');
    for (final x in r) {
      print('   ${x['name']}  ${(x['sql'] ?? '').toString().replaceAll(RegExp(r'\s+'), ' ')}');
    }
  }

  await plan('deliveryRepair', '''
      SELECT si.id FROM sales_invoices si
      WHERE si.is_deleted = 0 AND si.status NOT IN ('returned', 'cancelled') AND si.delivery_status = 'delivered'
        AND NOT EXISTS (SELECT 1 FROM journal_entries je WHERE je.reference_id = si.id
          AND je.reference_type IN ('sales_invoice', 'sale', 'deferred_sale_reversal')
          AND je.is_auto_posted = 1 AND je.is_deleted = 0)
      LIMIT 50''');
  await plan('missingSalesJE', '''
      SELECT si.id FROM sales_invoices si WHERE si.is_deleted = 0 AND NOT EXISTS (
        SELECT 1 FROM journal_entries je WHERE je.reference_id = si.id
          AND je.reference_type IN ('sale', 'sales_invoice') AND je.is_auto_posted = 1 AND je.is_deleted = 0)''');
  await plan('missingPurchaseJE', '''
      SELECT pi.id FROM purchase_invoices pi WHERE pi.is_deleted = 0 AND NOT EXISTS (
        SELECT 1 FROM journal_entries je WHERE je.reference_id = pi.id
          AND je.reference_type IN ('purchase', 'purchase_invoice') AND je.is_auto_posted = 1 AND je.is_deleted = 0)''');
  // قياس التدرّج: نفس استعلام repairAllMissingInvoiceJEs محدوداً بأول K فاتورة (K×4 ⇒ زمن ×16 إن كان O(N²)).
  if (args.contains('--scale')) {
    for (final k in [1000, 2000, 4000, 8000]) {
      final w = Stopwatch()..start();
      final r = await db.select('''
        SELECT count(*) AS c FROM sales_invoices si WHERE si.is_deleted = 0 AND si.id <= (SELECT id FROM sales_invoices ORDER BY id LIMIT 1 OFFSET ${k - 1})
          AND NOT EXISTS (SELECT 1 FROM journal_entries je WHERE je.reference_id = si.id
            AND je.reference_type IN ('sale', 'sales_invoice') AND je.is_auto_posted = 1 AND je.is_deleted = 0)''');
      print('SCALE original-form K=$k: ${w.elapsedMilliseconds}ms orphans=${r.first['c']}');
    }
    final w = Stopwatch()..start();
    final r = await db.select('''
        SELECT count(*) AS c FROM sales_invoices si WHERE si.is_deleted = 0 AND si.id NOT IN (
          SELECT je.reference_id FROM journal_entries je WHERE je.reference_type IN ('sale', 'sales_invoice')
            AND je.is_auto_posted = 1 AND je.is_deleted = 0 AND je.reference_id IS NOT NULL)''');
    print('NOTIN full N=${(await db.select('SELECT count(*) c FROM sales_invoices')).first['c']}: ${w.elapsedMilliseconds}ms orphans=${r.first['c']}');
  }
  final types = await db.select(
      'SELECT reference_type, is_auto_posted, count(*) AS c FROM journal_entries GROUP BY 1,2 ORDER BY 3 DESC LIMIT 30');
  print('JE reference types:');
  for (final t in types) {
    print('   ${t['reference_type']} auto=${t['is_auto_posted']} n=${t['c']}');
  }
  await db.close();
}
