// أداة الثوابت المالية (ت-1): أجزاء SQL المشتركة. النص واحد للمحركين؛ ما يختلف اسمُ دالة البحث في النص وحده.

/// نصف فلس: أي فرق بفلس واحد (0.001) مخالفة، وذيل الفاصلة العائمة ليس مخالفة.
const String kHalfFils = '0.0005';

/// استعلامٌ كل صفٍّ منه مخالفة. العمود الأول `k` نصٌّ ثابت يُعرّف الصف.
class CertQuery {
  const CertQuery(this.part, this.title, this.sql, {this.coverage = false, this.drill});

  /// `C08a`: الثابت ثم جزؤه.
  final String part;
  final String title;
  final String sql;

  /// صفوفه ليست مخالفات بل ما لا يمكن فحصه: يجعل الثابت «لم يُفحص» لا «ناجحاً».
  final bool coverage;

  /// يُشغَّل عند المخالفة فقط لتحديد المصدر.
  final String? drill;

  String get id => part.substring(0, 3);
}

/// القيد المحتسَب: مرحّل وغير محذوف (التعريف نفسه في balance_reconciliation_service).
String posted([String e = 'e']) => '($e.is_posted AND NOT $e.is_deleted)';

/// قيدٌ لم يُعكس بهويته (`reversal` يحمل رقم القيد لا رقم المستند).
/// `NOT IN` غير مترابط: `NOT EXISTS` لكل صف كان تربيعياً على قاعدة بلا فهرس مناسب.
String notReversed([String e = 'e']) => '''
$e.id NOT IN (SELECT rv.reference_id FROM journal_entries rv
              WHERE rv.reference_type = 'reversal' AND rv.reference_id IS NOT NULL AND ${posted('rv')})''';
/// الأكواد الافتراضية كما في `AccountingDao.accountPurposes`؛ الربط في `account_mappings` يتقدّم عليها.
const Map<String, String> kCertPurposes = {
  'cash': '1111',
  'bank': '1113',
  'click': '1116',
  'raw_materials': '1131',
  'packaging': '1132',
  'finished_goods': '1134',
  'inventory': '1136',
  'goods_in_transit': '1138',
  'semi_finished': '1139',
  'input_vat': '1141',
  'output_vat': '2121',
  'loyalty_liability': '2136',
  'sales': '4121',
  'sales_return': '4211',
  'sales_discount': '4212',
  'loyalty_deferral': '4213',
  'cash_rounding': '4320',
};

/// رقم الحساب من غرضه: الربط العام أولاً ثم الكود الافتراضي.
/// و`-1` إن غاب الحساب: `NULL` داخل `NOT IN` كان يُسقط كل السطور بصمت.
String account(String purpose) {
  final code = kCertPurposes[purpose]!;
  return "COALESCE((SELECT MIN(am.account_id) FROM account_mappings am"
      " WHERE am.purpose = '$purpose' AND am.cost_center_id IS NULL),"
      " (SELECT MIN(ac.id) FROM accounts ac WHERE ac.code = '$code'), -1)";
}

/// حسابات قيمة المخزون الخمسة. البضاعة في الطريق وتحت التشغيل لا تقابلهما كمية في مستودع.
String get inventoryAccounts => [
      for (final p in ['inventory', 'raw_materials', 'packaging', 'semi_finished', 'finished_goods']) account(p),
    ].join(', ');

/// قيودٌ تغيّر قيمة المخزون في الأستاذ بلا حركة كمية: تُستبعد باسمها لا بسماحية.
const String kValueOnlyInventoryEntries = "'landed_cost', 'landed_cost_void', "
    "'negative_stock_cost_adjustment', 'negative_stock_cost_adjustment_void', "
    "'manufacturing_overhead'";

const String kSaleEntries = "'sale', 'sales_invoice'";
const String kPurchaseEntries = "'purchase', 'purchase_invoice'";

/// فاتورة بيع حيّة (لا مرتجع ولا ملغاة).
String liveSale([String i = 'i']) => "(NOT $i.is_deleted AND $i.status NOT IN ('voided', 'cancelled', 'booked')"
    " AND COALESCE($i.sale_type, 'default') <> 'return')";

String liveReturn([String i = 'i']) =>
    "(NOT $i.is_deleted AND $i.status NOT IN ('voided', 'cancelled') AND $i.sale_type = 'return')";

/// طلب توصيل لم يُسلَّم: قيده `deferred_sale` بلا إيراد ولا ضريبة بعد، ويُعكس عند التسليم.
String get deferredInvoices => '''
SELECT df.reference_id FROM journal_entries df
WHERE df.reference_type = 'deferred_sale' AND df.reference_id IS NOT NULL AND ${posted('df')}
  AND df.reference_id NOT IN (
    SELECT dr.reference_id FROM journal_entries dr
    WHERE dr.reference_type = 'deferred_sale_reversal' AND dr.reference_id IS NOT NULL AND ${posted('dr')})''';

String stillDeferred([String i = 'i']) => '$i.id IN ($deferredInvoices)';
/// صافي (دائن − مدين) لسطور [lineFilter] في قيود [types] غير المعكوسة، لكل `reference_id`.
String entrySums(String types, String lineFilter) => '''
SELECT e.reference_id AS doc_id, SUM(l.credit - l.debit) AS v
FROM journal_entries e
JOIN journal_entry_lines l ON l.entry_id = e.id
JOIN accounts a ON a.id = l.account_id
WHERE e.reference_type IN ($types) AND ${posted()} AND ${notReversed()} AND $lineFilter
GROUP BY e.reference_id''';

/// رصيد (مدين − دائن) لكل حساب من القيود المحتسَبة.
String ledgerByAccount([String extra = '']) => '''
SELECT l.account_id, SUM(l.debit - l.credit) AS v
FROM journal_entry_lines l
JOIN journal_entries e ON e.id = l.entry_id
WHERE ${posted()}$extra
GROUP BY l.account_id''';

/// مرتجعٌ له مستند ← فاتورته الأصلية: المعرّف العالمي في الملاحظة حاسم، ثم العمود، ثم الرقم في الملاحظة
/// (القاعدة نفسها في `SalesReturnCapDao._returnDocLinksTo`).
String returnLinks({required bool pg}) {
  String pos(String s, String sub) => pg ? 'STRPOS($s, $sub)' : 'INSTR($s, $sub)';
  return '''
SELECT r.id AS doc_id, o.id AS orig_id
FROM sales_invoices r
JOIN sales_invoices o ON o.global_id = SUBSTR(r.notes, ${pos('r.notes', "'|gid:'")} + 5, 36)
WHERE ${liveReturn('r')} AND r.notes LIKE 'Return for invoice #%|gid:%'
UNION ALL
SELECT r.id, o.id
FROM sales_invoices r
JOIN sales_invoices o ON o.id = r.original_invoice_id
WHERE ${liveReturn('r')} AND COALESCE(r.notes, '') NOT LIKE 'Return for invoice #%|gid:%'
UNION ALL
SELECT r.id, o.id
FROM sales_invoices r
JOIN sales_invoices o ON r.notes = 'Return for invoice #' || CAST(o.id AS TEXT)
WHERE ${liveReturn('r')} AND r.original_invoice_id IS NULL''';
}

/// تقريبٌ لثلاث خانات يعمل على المحركين (`ROUND(double, n)` غير موجودة في PostgreSQL).
String round3(String x) => 'CAST(ROUND(CAST($x AS NUMERIC), 3) AS DOUBLE PRECISION)';

String text(String x) => 'CAST($x AS TEXT)';
