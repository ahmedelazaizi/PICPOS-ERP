// أداة الثوابت المالية (ت-1): ثوابت الأستاذ والصناديق والمخزون والأطراف والفترات.
import 'cert_sql.dart';

List<CertQuery> ledgerQueries() => [
      CertQuery('C01a', 'قيد مدينه لا يساوي دائنه', '''
SELECT 'entry=' || ${text('e.id')} AS k, e.entry_number, e.reference_type, e.reference_id,
       SUM(l.debit) AS debit, SUM(l.credit) AS credit, SUM(l.debit) - SUM(l.credit) AS diff
FROM journal_entries e
JOIN journal_entry_lines l ON l.entry_id = e.id
WHERE ${posted()}
GROUP BY e.id, e.entry_number, e.reference_type, e.reference_id
HAVING ABS(SUM(l.debit) - SUM(l.credit)) >= $kHalfFils
ORDER BY e.id'''),
      const CertQuery('C01b', 'سطر قيد بلا قيد', '''
SELECT 'line=' || CAST(l.id AS TEXT) AS k, l.entry_id, l.account_id, l.debit, l.credit
FROM journal_entry_lines l
LEFT JOIN journal_entries e ON e.id = l.entry_id
WHERE e.id IS NULL
ORDER BY l.id'''),
      CertQuery('C02a', 'مجموع المدين لا يساوي مجموع الدائن', '''
SELECT 'total' AS k, t.debit, t.credit, t.debit - t.credit AS diff
FROM (SELECT SUM(l.debit) AS debit, SUM(l.credit) AS credit
      FROM journal_entry_lines l
      JOIN journal_entries e ON e.id = l.entry_id
      WHERE ${posted()}) t
WHERE ABS(t.debit - t.credit) >= $kHalfFils'''),
      CertQuery('C03a', 'رصيد الحساب المخزَّن لا يساوي مجموع سطوره', '''
SELECT 'account=' || a.code AS k, a.id, a.name, a.balance AS stored, COALESCE(g.v, 0) AS ledger,
       a.balance - COALESCE(g.v, 0) AS diff
FROM accounts a
LEFT JOIN (${ledgerByAccount()}) g ON g.account_id = a.id
WHERE ABS(a.balance - COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY a.code'''),
      ..._safes(),
      ..._inventory(),
      ..._parties(),
      CertQuery('C19a', 'سطر مرحّل على حساب تجميعي', '''
SELECT 'line=' || ${text('l.id')} AS k, e.entry_number, a.code, a.name, l.debit, l.credit
FROM journal_entry_lines l
JOIN journal_entries e ON e.id = l.entry_id
JOIN accounts a ON a.id = l.account_id
WHERE ${posted()} AND a.account_nature = 'view'
ORDER BY l.id'''),
      ..._periods(),
      CertQuery('C21a', 'سطر إيراد أو مصروف بلا مركز تكلفة', '''
SELECT 'line=' || ${text('l.id')} AS k, e.entry_number, e.reference_type, e.reference_id,
       a.code, l.debit, l.credit
FROM journal_entry_lines l
JOIN journal_entries e ON e.id = l.entry_id
JOIN accounts a ON a.id = l.account_id
WHERE ${posted()} AND a.account_type IN ('revenue', 'contra_revenue', 'expense')
  AND COALESCE(e.reference_type, '') <> 'fiscal_close' AND l.cost_center_id IS NULL
ORDER BY l.id'''),
      CertQuery('C21b', 'سطر على مركز تكلفة غير موجود', '''
SELECT 'line=' || ${text('l.id')} AS k, e.entry_number, l.cost_center_id, l.debit, l.credit
FROM journal_entry_lines l
JOIN journal_entries e ON e.id = l.entry_id
LEFT JOIN cost_centers c ON c.id = l.cost_center_id
WHERE ${posted()} AND l.cost_center_id IS NOT NULL AND c.id IS NULL
ORDER BY l.id'''),
    ];

/// حساب الصندوق كما يختاره `resolveSafeGlAccount`: المربوط إن كان أصلاً، وإلا حساب نوع الصندوق.
/// صندوقان على حساب واحد يُجمعان قبل المقارنة.
List<CertQuery> _safes() => [
      CertQuery('C04a', 'أرصدة صناديق الحساب لا تساوي رصيده في الأستاذ', '''
SELECT 'account=' || COALESCE(a.code, '?') AS k, t.safe_count, t.safes, COALESCE(g.v, 0) AS ledger,
       t.safes - COALESCE(g.v, 0) AS diff
FROM (SELECT x.account_id, COUNT(*) AS safe_count, SUM(x.balance) AS safes
      FROM (SELECT s.balance,
                   CASE WHEN la.id IS NOT NULL THEN la.id
                        WHEN s.safe_type = 'bank' THEN ${account('bank')}
                        WHEN s.safe_type = 'click' THEN ${account('click')}
                        ELSE ${account('cash')} END AS account_id
            FROM safes s
            LEFT JOIN accounts la ON la.id = s.linked_account_id AND la.account_type = 'asset'
            WHERE s.deleted_at IS NULL) x
      GROUP BY x.account_id) t
LEFT JOIN accounts a ON a.id = t.account_id
LEFT JOIN (${ledgerByAccount()}) g ON g.account_id = t.account_id
WHERE ABS(t.safes - COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY a.code'''),
    ];

/// قيمة الحركة تُقرَّب لكل مستند ولكل حساب نوع، كما يُقرَّب سطر المخزون في القيد.
List<CertQuery> _inventory() {
  final movementValue = '''
SELECT ${round3('SUM(m.quantity * m.unit_cost)')} AS v, MIN(m.movement_type) AS movement_type
FROM stock_movements m
LEFT JOIN products p ON p.id = m.product_id
WHERE m.deleted_at IS NULL
GROUP BY CASE WHEN p.product_type IN ('raw_material', 'packaging', 'semi_finished', 'finished_goods')
              THEN p.product_type ELSE 'general' END,
         CASE WHEN m.reference_id IS NOT NULL
              THEN COALESCE(m.reference_type, '') || '#' || ${text('m.reference_id')}
                   || '#' || m.movement_type
                   || CASE WHEN m.reference_type = 'sales_return' THEN COALESCE(m.notes, '') ELSE '' END
              WHEN m.notes LIKE 'Bond #%' THEN m.notes
              ELSE 'movement#' || ${text('m.id')} END''';
  final ledgerLines = '''
FROM journal_entry_lines l
JOIN journal_entries e ON e.id = l.entry_id
WHERE ${posted()} AND l.account_id IN ($inventoryAccounts)
  AND COALESCE(e.reference_type, '') NOT IN ($kValueOnlyInventoryEntries)''';
  return [
    const CertQuery('C07a', 'رصيد الصنف لا يساوي حركاته أو أرصدة مستودعاته', '''
SELECT 'product=' || CAST(p.id AS TEXT) AS k, p.code, p.current_stock AS stored,
       COALESCE(m.q, 0) AS movements, COALESCE(b.q, 0) AS warehouses
FROM products p
LEFT JOIN (SELECT product_id, SUM(quantity) AS q FROM stock_movements
           WHERE deleted_at IS NULL GROUP BY product_id) m ON m.product_id = p.id
LEFT JOIN (SELECT product_id, SUM(quantity) AS q FROM inventory_balances
           GROUP BY product_id) b ON b.product_id = p.id
WHERE p.deleted_at IS NULL AND p.track_inventory
  AND (ABS(p.current_stock - COALESCE(m.q, 0)) >= $kHalfFils
       OR ABS(p.current_stock - COALESCE(b.q, 0)) >= $kHalfFils)
ORDER BY p.id'''),
    const CertQuery('C07b', 'رصيد الصنف في مستودع لا يساوي حركاته فيه', '''
SELECT 'product=' || CAST(t.product_id AS TEXT) || '/warehouse=' || CAST(t.warehouse_id AS TEXT) AS k,
       p.code, SUM(t.b) AS stored, SUM(t.m) AS movements, SUM(t.b) - SUM(t.m) AS diff
FROM (SELECT product_id, warehouse_id, quantity AS b, 0.0 AS m FROM inventory_balances
      UNION ALL
      SELECT product_id, warehouse_id, 0.0, quantity FROM stock_movements WHERE deleted_at IS NULL) t
JOIN products p ON p.id = t.product_id AND p.deleted_at IS NULL AND p.track_inventory
GROUP BY t.product_id, t.warehouse_id, p.code
HAVING ABS(SUM(t.b) - SUM(t.m)) >= $kHalfFils
ORDER BY t.product_id, t.warehouse_id'''),
    CertQuery('C08a', 'قيمة حركات المخزون لا تساوي حسابات المخزون', '''
SELECT 'inventory' AS k, m.v AS movements, g.v AS ledger, m.v - g.v AS diff
FROM (SELECT COALESCE(SUM(d.v), 0) AS v FROM ($movementValue) d) m
CROSS JOIN (SELECT COALESCE(SUM(l.debit - l.credit), 0) AS v $ledgerLines) g
WHERE ABS(m.v - g.v) >= $kHalfFils''', drill: '''
SELECT 'movements' AS side, d.movement_type AS kind, SUM(d.v) AS value
FROM ($movementValue) d GROUP BY d.movement_type
UNION ALL
SELECT 'ledger', COALESCE(e.reference_type, '-'), SUM(l.debit - l.credit) $ledgerLines
GROUP BY COALESCE(e.reference_type, '-')'''),
    // شطب نقص التحويل يُخرج قيمته من 1138 بلا حركة مخزون: يُستبعد هو وحده. وإرجاعه للمصدر له حركة فيبقى.
    CertQuery('C08b', 'البضاعة في الطريق لا تساوي المحوَّل غير المستلَم', '''
SELECT 'transit' AS k, m.v AS movements, g.v AS ledger, m.v - g.v AS diff
FROM (SELECT -COALESCE(SUM(d.v), 0) AS v FROM ($movementValue) d
      WHERE d.movement_type IN ('transfer_out', 'transfer_in')) m
CROSS JOIN (SELECT COALESCE(SUM(l.debit - l.credit), 0) AS v
            FROM journal_entry_lines l
            JOIN journal_entries e ON e.id = l.entry_id
            WHERE ${posted()} AND l.account_id = ${account('goods_in_transit')}
              AND NOT (COALESCE(e.reference_type, '') = 'wh_transfer_resolve'
                       AND NOT EXISTS (SELECT 1 FROM journal_entry_lines li
                                       WHERE li.entry_id = e.id AND li.account_id IN ($inventoryAccounts)))) g
WHERE ABS(m.v - g.v) >= $kHalfFils'''),
  ];
}

/// أنواع القيود التي يُعاد بناؤها من مستنداتها في C10؛ ما عداها يؤخذ من الأستاذ كما هو
/// (افتتاحي، شيكات، قيود يدوية) لأن مستنده ليس فاتورة ولا سنداً.
const _partyDocumentEntries = "'sale', 'sales_invoice', 'deferred_sale', 'deferred_sale_reversal', "
    "'sales_invoice_void', 'sales_return', 'return_cancel', 'receipt_voucher', 'payment_voucher', "
    "'sales_return_payout'";

/// قيد «عكس» مرتجع الشاشة: مستنده صف التسوية المعاكس (`sales_return_balance_reverse`)، فلا يُعد مرتين.
const _notReturnMirror = " AND NOT (COALESCE(e.reference_type, '') = 'reversal' AND EXISTS ("
    "SELECT 1 FROM journal_entries x WHERE x.id = e.reference_id AND x.reference_type = 'sales_return'))";

List<CertQuery> _parties() {
  const signed = "CASE t.transaction_type WHEN 'receipt' THEN 1 WHEN 'payment' THEN -1 ELSE 0 END";
  const atSale = '''
SELECT t.reference_id AS doc_id, SUM($signed * t.amount) AS v
FROM safe_transactions t
WHERE t.reference_type = 'sales_invoice' AND t.deleted_at IS NULL
GROUP BY t.reference_id''';
  final loyaltyShortfall = entrySums("'sales_return'", 'l.account_id = ${account('loyalty_deferral')}');
  return [
    CertQuery('C09a', 'رصيد الطرف لا يساوي حسابه في الأستاذ', '''
SELECT 'party=' || ${text('p.id')} AS k, p.name, p.balance AS stored,
       CASE WHEN p.is_supplier AND NOT p.is_customer THEN -1 ELSE 1 END * COALESCE(g.v, 0) AS ledger
FROM parties p
LEFT JOIN (${ledgerByAccount()}) g ON g.account_id = p.account_id
WHERE p.deleted_at IS NULL AND p.account_id IS NOT NULL
  AND ABS(p.balance - CASE WHEN p.is_supplier AND NOT p.is_customer THEN -1 ELSE 1 END
                      * COALESCE(g.v, 0)) >= $kHalfFils
ORDER BY p.id'''),
    const CertQuery('C09b', 'طرف له رصيد وليس له حساب في الأستاذ', '''
SELECT 'party=' || CAST(p.id AS TEXT) AS k, p.name, p.balance AS stored
FROM parties p
WHERE p.deleted_at IS NULL AND p.account_id IS NULL AND ABS(p.balance) >= $kHalfFils
ORDER BY p.id'''),
    // فاتورة: الإجمالي − التقريب − ما قُبض عندها. مستند مرتجع: عكسه. مرتجع بلا مستند: صف التسوية على الحساب.
    // سند: المبلغ + الخصم. والباقي (افتتاحي وشيكات ويدوي) من الأستاذ.
    CertQuery('C10a', 'رصيد العميل لا يساوي فواتيره ومرتجعاته وسنداته', '''
SELECT 'party=' || ${text('p.id')} AS k, p.name, p.balance AS stored,
       COALESCE(d.v, 0) + COALESCE(o.v, 0) AS documents,
       p.balance - COALESCE(d.v, 0) - COALESCE(o.v, 0) AS diff
FROM parties p
LEFT JOIN (
  SELECT z.party_id, SUM(z.v) AS v
  FROM (
    SELECT i.customer_id AS party_id,
           i.total - COALESCE(i.rounding_adjustment, 0) - COALESCE(r.v, 0) AS v
    FROM sales_invoices i
    LEFT JOIN ($atSale) r ON r.doc_id = i.id
    WHERE ${liveSale()}
    UNION ALL
    SELECT i.customer_id,
           -(i.total - COALESCE(i.rounding_adjustment, 0) + COALESCE(r.v, 0) - COALESCE(s.v, 0))
    FROM sales_invoices i
    LEFT JOIN ($atSale) r ON r.doc_id = i.id
    LEFT JOIN ($loyaltyShortfall) s ON s.doc_id = i.id
    WHERE ${liveReturn()}
    UNION ALL
    SELECT t.party_id, CASE WHEN t.category = 'sales_return_balance' THEN -t.amount ELSE t.amount END
    FROM safe_transactions t
    WHERE t.deleted_at IS NULL AND t.transaction_type = 'memo'
      AND t.category IN ('sales_return_balance', 'sales_return_balance_reverse')
    UNION ALL
    SELECT t.party_id, -($signed) * (t.amount + COALESCE(t.discount, 0))
    FROM safe_transactions t
    WHERE t.deleted_at IS NULL AND t.transaction_type IN ('receipt', 'payment')
      AND COALESCE(t.reference_type, '') NOT IN ('sales_invoice', 'sales_return', 'sales_return_reverse',
                                                 'return_cancel', 'shift_closing', 'shift_close')
  ) z
  WHERE z.party_id IS NOT NULL
  GROUP BY z.party_id
) d ON d.party_id = p.id
LEFT JOIN (${ledgerByAccount(" AND COALESCE(e.reference_type, '') NOT IN ($_partyDocumentEntries)$_notReturnMirror")}) o
  ON o.account_id = p.account_id
WHERE p.deleted_at IS NULL AND p.is_customer AND NOT p.is_supplier
  AND ABS(p.balance - COALESCE(d.v, 0) - COALESCE(o.v, 0)) >= $kHalfFils
ORDER BY p.id'''),
    CertQuery('C23a', 'رصيد «العميل النقدي» ليس صفراً', '''
SELECT 'party=' || ${text('p.id')} AS k, p.name, p.balance AS stored
FROM parties p
WHERE p.system_role = 'cash_customer' AND ABS(p.balance) >= $kHalfFils'''),
    CertQuery('C23b', 'فاتورة بلا عميل أو على «العميل النقدي» وعليها باقٍ', '''
SELECT 'invoice=' || ${text('i.id')} AS k, i.invoice_number, i.total, i.paid,
       COALESCE(i.rounding_adjustment, 0) AS rounding,
       i.total - i.paid - COALESCE(i.rounding_adjustment, 0) AS remaining
FROM sales_invoices i
LEFT JOIN parties p ON p.id = i.customer_id
WHERE ${liveSale()} AND (i.customer_id IS NULL OR p.system_role = 'cash_customer')
  AND i.total - i.paid - COALESCE(i.rounding_adjustment, 0) >= $kHalfFils
ORDER BY i.id'''),
  ];
}

/// قيدٌ كُتب **بعد** إقفال فترته. ما كُتب قبله ثم أُقفلت الفترة عليه سليم.
List<CertQuery> _periods() {
  String after(String table, String tag) => '''
SELECT '$tag=' || ${text('p.id')} || '/entry=' || ${text('e.id')} AS k, p.name, e.entry_number,
       e.reference_type, e.entry_date, e.created_at, p.closed_at
FROM journal_entries e
JOIN $table p ON e.entry_date BETWEEN p.start_date AND p.end_date
WHERE ${posted()} AND p.is_closed AND p.deleted_at IS NULL AND e.created_at > p.closed_at
  AND COALESCE(e.reference_type, '') NOT IN ('fiscal_close', 'fiscal_open')
ORDER BY e.id''';
  return [
    CertQuery('C20a', 'قيد في شهر مقفل', after('accounting_periods', 'period')),
    CertQuery('C20b', 'قيد في سنة مقفلة', after('fiscal_years', 'year')),
    CertQuery('C20c', 'فترة مقفلة بلا وقت إقفال، فلا يُعرف ما كُتب بعده', '''
SELECT 'period=' || ${text('id')} AS k, name FROM accounting_periods
WHERE is_closed AND closed_at IS NULL AND deleted_at IS NULL
UNION ALL
SELECT 'year=' || ${text('id')}, name FROM fiscal_years
WHERE is_closed AND closed_at IS NULL AND deleted_at IS NULL''', coverage: true),
  ];
}
