// DEFECT-107 — إصلاحات الإقلاع «فاتورة بلا قيد» كانت O(N×M): NOT EXISTS مترابط على journal_entries
// يختار المخطِّط له فهرس is_deleted (بلا إحصاءات) فيمسح ~كل القيود لكل فاتورة. على 40 ألف فاتورة
// علق الإقلاع أكثر من 30 دقيقة. هذا الاختبار يقيس زمن `repairAllMissingInvoiceJEs` (وهي أول ما
// يمسّه الاستعلام) عند N ثم 4N ويفشل إن زاد الزمن أكثر من ضعف التناسب الخطي (> 8×).
import 'package:flutter_test/flutter_test.dart';
import 'package:picpos_erp/data/database/database.dart';
import 'package:picpos_erp/data/database/migrations/hot_indexes.dart';

Future<void> _seed(AppDatabase db, int n) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await db.customStatement('DELETE FROM journal_entries');
  await db.customStatement('DELETE FROM sales_invoices');
  await db.customStatement('DELETE FROM purchase_invoices');
  await db.customStatement('''
    WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < $n)
    INSERT INTO sales_invoices (id, invoice_number, warehouse_id, user_id, invoice_date, status, delivery_status, is_deleted)
    SELECT i, 'T-' || i, 1, 1, 1700000000, 'completed', 'delivered', 0 FROM s''');
  // قيد البيع + قيد ثانٍ لكل فاتورة (كولاء/وردية) كما في القاعدة الاصطناعية (~2 قيد لكل فاتورة).
  await db.customStatement('''
    WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < $n)
    INSERT INTO journal_entries (entry_number, entry_date, reference_type, reference_id, is_auto_posted, is_posted, is_deleted)
    SELECT 'JE-S-' || i, 1700000000, 'sales_invoice', i, 1, 1, 0 FROM s''');
  await db.customStatement('''
    WITH RECURSIVE s(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM s WHERE i < $n)
    INSERT INTO journal_entries (entry_number, entry_date, reference_type, reference_id, is_auto_posted, is_posted, is_deleted)
    SELECT 'JE-L-' || i, 1700000000, 'loyalty_earn', i, 1, 1, 0 FROM s''');
}

Future<int> _timeMs(AppDatabase db) async {
  final w = Stopwatch()..start();
  await db.repairFailedDeliveryAutoposts();
  final c = await db.repairAllMissingInvoiceJEs();
  w.stop();
  expect(c['totalScanned'], 0, reason: 'كل فاتورة لها قيد: لا يتيم');
  return w.elapsedMilliseconds;
}

void main() {
  late AppDatabase db;
  setUp(() async {
    db = AppDatabase.forTesting();
    await db.customSelect('SELECT 1').get();
    await ensureHotPathIndexes(db); // فهرس is_deleted هو الذي يجذب المخطِّط
  });
  tearDown(() async => db.close());

  test('زمن إصلاح القيود المفقودة لا يتجاوز 8× عند ×4 حجماً (خطي لا تربيعي)', () async {
    const n = 1000;
    await _seed(db, n);
    final t1 = await _timeMs(db);
    await _seed(db, n * 4);
    final t4 = await _timeMs(db);
    final base = t1 < 25 ? 25 : t1;
    // ignore: avoid_print
    print('[DEFECT-107] N=$n: ${t1}ms · N=${n * 4}: ${t4}ms · ratio=${(t4 / base).toStringAsFixed(1)}');
    expect(t4, lessThanOrEqualTo(base * 8), reason: 'نمو تربيعي: ${t1}ms → ${t4}ms');
  });

  test('الفواتير بلا قيد تُكتشف كما كانت (النتيجة لم تتغير)', () async {
    await _seed(db, 200);
    await db.customStatement(
        "UPDATE journal_entries SET is_deleted = 1 WHERE reference_type = 'sales_invoice' AND reference_id IN (5, 6, 7)");
    final rows = await db.customSelect('''
      SELECT si.id FROM sales_invoices si WHERE si.is_deleted = 0 AND si.id NOT IN (
        SELECT je.reference_id FROM journal_entries je WHERE je.reference_type IN ('sale', 'sales_invoice')
          AND je.is_auto_posted = 1 AND je.is_deleted = 0 AND je.reference_id IS NOT NULL) ORDER BY si.id''').get();
    expect(rows.map((r) => r.data['id']).toList(), [5, 6, 7]);
    final c = await db.repairAllMissingInvoiceJEs();
    expect(c['totalScanned'], 3);
  });
}
