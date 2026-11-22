// فهارس خام (بلا تغيير في تعريفات Drift ولا schemaVersion) على المسار الساخن لحفظ فاتورة بيع.
//
// تُنشأ في مرحلة الإقلاع الحاجبة (database_startup.dart ← _runStartupPatches) على المحرّكين، وكلها
// `CREATE INDEX IF NOT EXISTS` عاديّة (غير فريدة عمداً: قد توجد تكرارات قديمة، ولا يجوز أن يكسر الإقلاع
// بيانات قائمة). الأثر على الأرقام المالية صفر: تغيّر خطة التنفيذ فقط لا نتيجة الاستعلام.
//
//  • idx_journal_entries_entry_number  ← فحص isTaken (document_sequence_allocator.dart) كان SCAN لكل قيد.
//  • idx_sales_invoices_invoice_number ← invoiceNumberInUse (database_numbering.dart) كان SCAN ما لم يُنشأ
//    الفهرس الفريد الجزئي المشروط بإعداد enforce_unique_invoice_numbers؛ هذا يخدمه بغض النظر عن الإعداد.
//  • idx_sales_invoices_created_order  ← MAX(order_number) WHERE created_at >= ? (getNextDailyOrderNumber).
//  • idx_stock_movements_returns_lookup (قائم سابقاً) ← مُنتقل إلى هنا بنصّه دون تغيير.
import 'package:flutter/foundation.dart' show debugPrint;

import '../database.dart';

/// (الاسم، جملة الإنشاء) — مصدر واحد تقرؤه الحراس والاختبارات.
const List<(String, String)> kHotPathIndexes = [
  (
    'idx_stock_movements_returns_lookup',
    'CREATE INDEX IF NOT EXISTS idx_stock_movements_returns_lookup '
        'ON stock_movements (reference_type, reference_id, movement_type, product_id)',
  ),
  // (أ٢) استعلام A: SUM كل سطور الحساب بفهرس مغطٍّ بلا ربط، والقيود غير المحتسَبة
  // (is_deleted = true) بفهرس صغير. راجع ledgerBalancesFor في accounting_dao_writes.dart.
  (
    'idx_journal_entry_lines_account_amounts',
    'CREATE INDEX IF NOT EXISTS idx_journal_entry_lines_account_amounts '
        'ON journal_entry_lines (account_id, entry_id, debit, credit)',
  ),
  (
    'idx_journal_entries_is_deleted',
    'CREATE INDEX IF NOT EXISTS idx_journal_entries_is_deleted '
        'ON journal_entries (is_deleted)',
  ),
  (
    'idx_journal_entries_entry_number',
    'CREATE INDEX IF NOT EXISTS idx_journal_entries_entry_number '
        'ON journal_entries (entry_number)',
  ),
  (
    'idx_sales_invoices_invoice_number',
    'CREATE INDEX IF NOT EXISTS idx_sales_invoices_invoice_number '
        'ON sales_invoices (invoice_number)',
  ),
  (
    'idx_sales_invoices_created_order',
    'CREATE INDEX IF NOT EXISTS idx_sales_invoices_created_order '
        'ON sales_invoices (created_at, order_number)',
  ),
];

/// يضمن الفهارس أعلاه. idempotent، ولا يرمي: فشل فهرس لا يُفشل الإقلاع (يُسجَّل فقط).
Future<void> ensureHotPathIndexes(AppDatabase db) async {
  for (final (name, sql) in kHotPathIndexes) {
    try {
      await db.customStatement(sql);
    } catch (e) {
      debugPrint('[Startup] hotPathIndex $name: $e');
    }
  }
}
