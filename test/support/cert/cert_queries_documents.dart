// أداة الثوابت المالية (ت-1): ثوابت الفواتير والمرتجعات والضريبة والورديات والطاولات والطابور.
import 'cert_sql.dart';

List<CertQuery> documentQueries({required bool pg}) => [
      ..._invoices(),
      ..._tax(),
      ..._returnCap(pg: pg),
      ..._identity(),
      ..._shifts(),
      ..._tablesAndOutbox(),
      ..._revenue(),
    ];

List<CertQuery> _invoices() => [
      CertQuery('C05a', 'فاتورة بيع بلا قيد أو بأكثر من قيد', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.total, COUNT(e.id) AS entries
FROM sales_invoices i
LEFT JOIN journal_entries e
  ON e.reference_id = i.id AND ${posted()} AND ${notReversed()}
 AND (e.reference_type IN ($kSaleEntries)
      OR (e.reference_type = 'deferred_sale' AND e.reference_id IN ($deferredInvoices)))

WHERE ${liveSale()} AND i.total >= $kHalfFils
GROUP BY i.id, i.invoice_number, i.total
HAVING COUNT(e.id) <> 1
ORDER BY i.id'''),
      CertQuery('C05b', 'مستند مرتجع بلا قيد أو بأكثر من قيد', '''
SELECT 'return=' || ${text('i.id')} AS k, i.invoice_number, i.total, COUNT(e.id) AS entries
FROM sales_invoices i
LEFT JOIN journal_entries e
  ON e.reference_id = i.id AND e.reference_type = 'sales_return' AND ${posted()} AND ${notReversed()}
WHERE ${liveReturn()} AND i.total >= $kHalfFils
GROUP BY i.id, i.invoice_number, i.total
HAVING COUNT(e.id) <> 1
ORDER BY i.id'''),
      CertQuery('C06a', 'إجمالي الفاتورة لا يساوي مكوّنات رأسها', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.subtotal, i.discount, i.tax,
       i.delivery_fee, i.total,
       i.total - (i.subtotal - i.discount + i.tax + i.delivery_fee) AS diff
FROM sales_invoices i
WHERE ${liveSale()}
  AND ABS(i.total - (i.subtotal - i.discount + i.tax + i.delivery_fee)) >= $kHalfFils
ORDER BY i.id'''),
      // السطر المحفوظ شامل الضريبة في البيع، وصافٍ في بعض مستندات المرتجع القادمة من جهاز؛
      // فالمقبول مطابقةٌ بالفلس لأحد أساسات الرأس الثلاثة، لا سماحية.
      CertQuery('C06b', 'مجموع السطور لا يطابق رأس الفاتورة', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.total, i.delivery_fee, i.subtotal,
       i.discount, SUM(x.total) AS lines, SUM(x.total) - (i.total - i.delivery_fee) AS diff
FROM sales_invoices i
JOIN sales_invoice_items x ON x.invoice_id = i.id AND x.deleted_at IS NULL
WHERE NOT i.is_deleted
GROUP BY i.id, i.invoice_number, i.total, i.delivery_fee, i.subtotal, i.discount
HAVING ABS(SUM(x.total) - (i.total - i.delivery_fee)) >= $kHalfFils
   AND ABS(SUM(x.total) - (i.subtotal - i.discount)) >= $kHalfFils
   AND ABS(SUM(x.total) - i.subtotal) >= $kHalfFils
ORDER BY i.id'''),
      CertQuery('C06c', 'ضريبة السطور لا تساوي ضريبة الرأس', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.tax,
       SUM(COALESCE(x.tax_amount, 0)) AS line_tax, SUM(COALESCE(x.tax_amount, 0)) - i.tax AS diff
FROM sales_invoices i
JOIN sales_invoice_items x ON x.invoice_id = i.id AND x.deleted_at IS NULL
WHERE ${liveSale()}
GROUP BY i.id, i.invoice_number, i.tax
HAVING ABS(SUM(COALESCE(x.tax_amount, 0)) - i.tax) >= $kHalfFils
ORDER BY i.id'''),
      CertQuery('C06d', 'فاتورة بلا سطور', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.total
FROM sales_invoices i
WHERE ${liveSale()} AND i.total >= $kHalfFils
  AND NOT EXISTS (SELECT 1 FROM sales_invoice_items x WHERE x.invoice_id = i.id AND x.deleted_at IS NULL)
ORDER BY i.id'''),
    ];

/// المقارنة لكل مستند لا للمجموع: خطآن متعاكسان لا يخفي أحدهما الآخر.
List<CertQuery> _tax() {
  final output = 'l.account_id = ${account('output_vat')}';
  final input = 'l.account_id = ${account('input_vat')}';
  return [
    CertQuery('C11a', 'ضريبة فاتورة البيع لا تساوي ضريبة المخرجات في قيدها', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.tax, COALESCE(g.v, 0) AS ledger,
       i.tax - COALESCE(g.v, 0) AS diff
FROM sales_invoices i
LEFT JOIN (${entrySums(kSaleEntries, output)}) g ON g.doc_id = i.id
WHERE ${liveSale()} AND NOT ${stillDeferred()} AND ABS(i.tax - COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY i.id'''),
    CertQuery('C11b', 'ضريبة مستند المرتجع لا تساوي عكسها في قيده', '''
SELECT 'return=' || ${text('i.id')} AS k, i.invoice_number, i.tax, -COALESCE(g.v, 0) AS ledger,
       i.tax + COALESCE(g.v, 0) AS diff
FROM sales_invoices i
LEFT JOIN (${entrySums("'sales_return'", output)}) g ON g.doc_id = i.id
WHERE ${liveReturn()} AND ABS(i.tax + COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY i.id'''),
    CertQuery('C11c', 'ضريبة فاتورة الشراء لا تساوي ضريبة المدخلات في قيدها', '''
SELECT 'purchase=' || ${text('i.id')} AS k, i.invoice_number, i.tax, -COALESCE(g.v, 0) AS ledger,
       i.tax + COALESCE(g.v, 0) AS diff
FROM purchase_invoices i
LEFT JOIN (${entrySums(kPurchaseEntries, input)}) g ON g.doc_id = i.id
WHERE NOT i.is_deleted AND i.status NOT IN ('voided', 'cancelled')
  AND ABS(i.tax + COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY i.id'''),
    // قيد مرتجع الشراء يحمل رقم الفاتورة الأصلية، وعكسُه بالنوع نفسه: فيُجمعان لكل فاتورة.
    CertQuery('C11d', 'ضريبة مرتجعات الشراء لا تساوي عكسها في الأستاذ', '''
SELECT 'purchase=' || ${text('t.doc_id')} AS k, SUM(t.doc) AS returns_tax, SUM(t.gl) AS ledger,
       SUM(t.doc) - SUM(t.gl) AS diff
FROM (SELECT r.original_invoice_id AS doc_id, r.tax AS doc, 0.0 AS gl
      FROM purchase_returns r WHERE NOT r.is_deleted
      UNION ALL
      SELECT e.reference_id, 0.0, l.credit - l.debit
      FROM journal_entries e
      JOIN journal_entry_lines l ON l.entry_id = e.id
      WHERE e.reference_type = 'purchase_return' AND ${posted()} AND $input) t
GROUP BY t.doc_id
HAVING ABS(SUM(t.doc) - SUM(t.gl)) >= $kHalfFils
ORDER BY t.doc_id'''),
    // مرتجع الشاشة المحلية بلا مستند: لا رقم ضريبة يقابل قيده، فيُفحص سقفُه.
    CertQuery('C11e', 'ضريبة مرتجعات الفاتورة في الأستاذ تتجاوز ضريبتها', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.tax, g.v AS returned_tax
FROM sales_invoices i
JOIN (SELECT e.reference_id AS doc_id, SUM(l.debit - l.credit) AS v
      FROM journal_entries e
      JOIN journal_entry_lines l ON l.entry_id = e.id
      WHERE e.reference_type IN ('sales_return', 'return_cancel') AND ${posted()} AND ${notReversed()}
        AND $output
      GROUP BY e.reference_id) g ON g.doc_id = i.id
WHERE ${liveSale()} AND g.v - i.tax >= $kHalfFils
ORDER BY i.id'''),
  ];
}

/// المرتجع يُحفظ بشكلين متنافيين: مستند (`sale_type = 'return'`)، أو حركات وصفوف خزنة برقم الأصل بلا مستند.
List<CertQuery> _returnCap({required bool pg}) {
  final links = returnLinks(pg: pg);
  return [
    CertQuery('C12a', 'قيمة المرتجعات تتجاوز إجمالي الفاتورة', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.total, SUM(t.v) AS returned,
       SUM(t.v) - i.total AS excess
FROM (SELECT w.orig_id AS doc_id, r.total AS v
      FROM ($links) w JOIN sales_invoices r ON r.id = w.doc_id
      UNION ALL
      SELECT s.reference_id,
             CASE WHEN s.category IN ('sales_return', 'sales_return_balance') THEN s.amount
                  ELSE -s.amount END
      FROM safe_transactions s
      WHERE s.deleted_at IS NULL
        AND s.reference_type IN ('sales_return', 'sales_return_reverse', 'return_cancel')
        AND s.category IN ('sales_return', 'sales_return_balance', 'sales_return_reverse',
                           'sales_return_balance_reverse', 'return_cancel')) t
JOIN sales_invoices i ON i.id = t.doc_id AND ${liveSale()}
GROUP BY i.id, i.invoice_number, i.total
HAVING SUM(t.v) - i.total >= $kHalfFils
ORDER BY i.id'''),
    CertQuery('C12b', 'كمية مرتجعة من صنف تتجاوز المباعة منه', '''
SELECT 'invoice=' || ${text('t.doc_id')} || '/product=' || ${text('t.product_id')} AS k,
       i.invoice_number, SUM(t.sold) AS sold, SUM(t.back) AS returned
FROM (SELECT x.invoice_id AS doc_id, x.product_id,
             x.quantity * CASE WHEN x.quantity_in_base > 0 THEN x.quantity_in_base ELSE 1 END AS sold,
             0.0 AS back
      FROM sales_invoice_items x WHERE x.deleted_at IS NULL
      UNION ALL
      SELECT w.orig_id, x.product_id, 0.0,
             x.quantity * CASE WHEN x.quantity_in_base > 0 THEN x.quantity_in_base ELSE 1 END
      FROM ($links) w
      JOIN sales_invoice_items x ON x.invoice_id = w.doc_id AND x.deleted_at IS NULL
      UNION ALL
      SELECT m.reference_id, m.product_id, 0.0,
             CASE WHEN m.movement_type = 'return' THEN ABS(m.quantity) ELSE -ABS(m.quantity) END
      FROM stock_movements m
      WHERE m.deleted_at IS NULL
        AND ((m.reference_type = 'sales_return' AND m.movement_type = 'return')
             OR (m.reference_type = 'return_cancel' AND m.movement_type = 'return_cancel'))) t
JOIN sales_invoices i ON i.id = t.doc_id AND ${liveSale()}
GROUP BY t.doc_id, t.product_id, i.invoice_number
HAVING SUM(t.back) - SUM(t.sold) >= $kHalfFils
ORDER BY t.doc_id, t.product_id'''),
  ];
}

List<CertQuery> _identity() {
  String duplicate(String column, String table) => '''
SELECT '$column=' || $column AS k, COUNT(*) AS copies, MIN(id) AS first_id, MAX(id) AS last_id
FROM $table
WHERE $column IS NOT NULL
GROUP BY $column
HAVING COUNT(*) > 1
ORDER BY MIN(id)''';
  return [
    CertQuery('C13a', 'رقم فاتورة بيع مكرر', duplicate('invoice_number', 'sales_invoices')),
    CertQuery('C13b', 'معرّف فاتورة بيع مكرر', duplicate('global_id', 'sales_invoices')),
    CertQuery('C13c', 'رقم فاتورة شراء مكرر', duplicate('invoice_number', 'purchase_invoices')),
    CertQuery('C13d', 'معرّف فاتورة شراء مكرر', duplicate('global_id', 'purchase_invoices')),
  ];
}

List<CertQuery> _shifts() {
  // صندوق صاحب الوردية يوم فُتحت: `cashDrawerOwners(shift.startTime)`.
  const drawers = '''
SELECT DISTINCT s0.id AS shift_id, r.safe_id
FROM shifts s0
JOIN account_access_rules r ON r.scope_id = s0.user_id AND r.scope_kind = 'user' AND r.default_for = 'sales'
 AND r.created_at <= s0.start_time AND (r.deleted_at IS NULL OR r.deleted_at > s0.start_time)
JOIN safes sf ON sf.id = r.safe_id AND sf.safe_type = 'cash' ''';
  // النافذة وحسم ثانية الحد برقم صف التصريف: كما في `computeShiftDrawerScope` و`_shiftBoundaryIds`.
  // الحدّان مجمَّعان مسبقاً: استعلامٌ مترابط لكل حركة كان يأخذ دقائق على ألف فاتورة.
  const recomputed = '''
SELECT s.id, s.opening_balance, s.expected_cash AS stored,
       s.opening_balance + COALESCE(SUM(
         CASE WHEN (t.created_at > s.start_time OR t.id > COALESCE(a.id, 0))
               AND (t.created_at < s.end_time OR z.id IS NULL OR t.id < z.id)
              THEN CASE t.transaction_type WHEN 'receipt' THEN t.amount WHEN 'payment' THEN -t.amount ELSE 0 END
              ELSE 0 END), 0) AS recomputed
FROM shifts s
JOIN ($drawers) d ON d.shift_id = s.id
LEFT JOIN (SELECT s1.id AS shift_id, MAX(c.id) AS id
           FROM shifts s1
           JOIN safe_transactions c ON c.category = 'shift_closing' AND c.user_id = s1.user_id
            AND c.created_at = s1.start_time AND c.reference_id <> s1.id
           GROUP BY s1.id) a ON a.shift_id = s.id
LEFT JOIN (SELECT reference_id AS shift_id, MIN(id) AS id FROM safe_transactions
           WHERE category = 'shift_closing' GROUP BY reference_id) z ON z.shift_id = s.id
LEFT JOIN safe_transactions t ON t.safe_id = d.safe_id AND t.created_at BETWEEN s.start_time AND s.end_time
 AND t.category NOT IN ('shift_closing', 'shift_variance')
WHERE s.status = 'closed' AND s.deleted_at IS NULL
GROUP BY s.id, s.opening_balance, s.expected_cash''';
  return [
    const CertQuery('C14a', 'أكثر من وردية مفتوحة للمستخدم', '''
SELECT 'user=' || CAST(user_id AS TEXT) AS k, COUNT(*) AS open_shifts,
       MIN(id) AS first_shift, MAX(id) AS last_shift
FROM shifts
WHERE status IN ('open', 'closing') AND deleted_at IS NULL
GROUP BY user_id
HAVING COUNT(*) > 1'''),
    const CertQuery('C15a', 'فرق الوردية لا يساوي الفعلي ناقص المتوقع', '''
SELECT 'shift=' || CAST(id AS TEXT) AS k, expected_cash, actual_cash, variance,
       variance - (actual_cash - expected_cash) AS diff
FROM shifts
WHERE status = 'closed' AND deleted_at IS NULL
  AND (variance IS NULL OR actual_cash IS NULL OR expected_cash IS NULL
       OR ABS(variance - (actual_cash - expected_cash)) >= $kHalfFils)
ORDER BY id'''),
    const CertQuery('C15b', 'المتوقع لا يساوي الافتتاح وحركات صندوق الوردية', '''
SELECT 'shift=' || CAST(q.id AS TEXT) AS k, q.opening_balance, q.stored, q.recomputed,
       q.stored - q.recomputed AS diff
FROM ($recomputed) q
WHERE ABS(q.stored - q.recomputed) >= $kHalfFils
ORDER BY q.id'''),
    CertQuery('C15c', 'فرق الوردية لم يُرحَّل بقيمته', '''
SELECT 'shift=' || ${text('s.id')} AS k, s.variance, COALESCE(g.v, 0) AS ledger
FROM shifts s
LEFT JOIN (SELECT e.reference_id AS doc_id, SUM(l.debit) AS v
           FROM journal_entries e JOIN journal_entry_lines l ON l.entry_id = e.id
           WHERE e.reference_type = 'shift_close' AND ${posted()} AND ${notReversed()}
           GROUP BY e.reference_id) g ON g.doc_id = s.id
WHERE s.status = 'closed' AND s.deleted_at IS NULL
  AND ABS(ABS(COALESCE(s.variance, 0)) - COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY s.id'''),
    const CertQuery('C15d', 'وردية بلا صندوق مخصَّص: لا يمكن إعادة حساب متوقعها', '''
SELECT 'shift=' || CAST(s.id AS TEXT) AS k, s.user_id, s.expected_cash
FROM shifts s
LEFT JOIN ($drawers) d ON d.shift_id = s.id
WHERE s.status = 'closed' AND s.deleted_at IS NULL AND d.shift_id IS NULL
ORDER BY s.id''', coverage: true),
  ];
}

List<CertQuery> _tablesAndOutbox() => [
      CertQuery('C16a', 'فاتورة الطاولة لا تساوي دفعاتها المثبتة', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.total, COALESCE(p.v, 0) AS settled,
       i.total - COALESCE(p.v, 0) AS diff
FROM sales_invoices i
LEFT JOIN (SELECT invoice_id, SUM(amount) AS v FROM table_order_payments
           WHERE status = 'settled' AND deleted_at IS NULL GROUP BY invoice_id) p ON p.invoice_id = i.id
WHERE ${liveSale()} AND (i.sale_type = 'table' OR p.invoice_id IS NOT NULL)
  AND ABS(i.total - COALESCE(p.v, 0)) >= $kHalfFils
ORDER BY i.id'''),
      const CertQuery('C16b', 'حجز دفعة طاولة عالق', '''
SELECT 'payment=' || CAST(id AS TEXT) AS k, table_order_id, amount, status
FROM table_order_payments
WHERE status = 'pending' AND deleted_at IS NULL
ORDER BY id'''),
      const CertQuery('C17a', 'صفوف لم تصل من الطابور', '''
SELECT status || '/' || table_name AS k, COUNT(*) AS n, MIN(id) AS first_id, MAX(id) AS last_id,
       MAX(last_error) AS last_error
FROM sync_outbox
WHERE status NOT IN ('synced', 'dead_letter')
GROUP BY status, table_name
ORDER BY status, table_name'''),
      const CertQuery('C17b', 'رسالة ميتة بلا تفسير', '''
SELECT 'outbox=' || CAST(id AS TEXT) AS k, table_name, operation, attempts
FROM sync_outbox
WHERE status = 'dead_letter' AND TRIM(COALESCE(last_error, '')) = ''
ORDER BY id'''),
    ];

/// صافي البيع في المستند (الإجمالي − الضريبة) = صافي الإيراد في قيده. التقريب النقدي ليس إيراد بيع،
/// واستبدال النقاط يُقيَّد على التزامها لا على خصم المبيعات.
List<CertQuery> _revenue() {
  final lines = "((a.account_type IN ('revenue', 'contra_revenue')"
      " AND l.account_id NOT IN (${account('cash_rounding')}, ${account('loyalty_deferral')}))"
      " OR l.account_id = ${account('loyalty_liability')})";
  return [
    CertQuery('C22a', 'صافي الفاتورة لا يساوي إيرادها في الأستاذ', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.total - i.tax AS net,
       COALESCE(g.v, 0) AS ledger, i.total - i.tax - COALESCE(g.v, 0) AS diff
FROM sales_invoices i
LEFT JOIN (${entrySums(kSaleEntries, lines)}) g ON g.doc_id = i.id
WHERE ${liveSale()} AND NOT ${stillDeferred()} AND ABS(i.total - i.tax - COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY i.id'''),
    CertQuery('C22b', 'صافي مستند المرتجع لا يساوي مردوداته في الأستاذ', '''
SELECT 'return=' || ${text('i.id')} AS k, i.invoice_number, i.total - i.tax AS net,
       -COALESCE(g.v, 0) AS ledger, i.total - i.tax + COALESCE(g.v, 0) AS diff
FROM sales_invoices i
LEFT JOIN (${entrySums("'sales_return'", lines)}) g ON g.doc_id = i.id
WHERE ${liveReturn()} AND ABS(i.total - i.tax + COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY i.id'''),
    // قيد يدوي أو سند على حساب المبيعات: الأستاذ يزيد عن التقرير وعن الفواتير.
    CertQuery('C22c', 'قيد على حسابات المبيعات من خارج مستندات البيع', '''
SELECT 'entry=' || ${text('e.id')} AS k, e.entry_number, e.reference_type, e.reference_id,
       SUM(l.credit - l.debit) AS amount
FROM journal_entries e
JOIN journal_entry_lines l ON l.entry_id = e.id
WHERE ${posted()}
  AND l.account_id IN (${account('sales')}, ${account('sales_return')}, ${account('sales_discount')})
  AND COALESCE(e.reference_type, '') NOT IN ($kSaleEntries, 'sales_invoice_void', 'sales_return',
      'return_cancel', 'reversal', 'fiscal_close')
GROUP BY e.id, e.entry_number, e.reference_type, e.reference_id
HAVING ABS(SUM(l.credit - l.debit)) >= $kHalfFils
ORDER BY e.id'''),
  ];
}
