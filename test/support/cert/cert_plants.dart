// أداة الثوابت المالية (ت-1): مخالفة مزروعة لكل جزء من كل ثابت، وبفلس واحد حيث الثابت مبلغ.
//
// الزرع لا يمسّ جداول القاعدة: كل جدول يُحجب بنسخة مؤقتة (`TEMP`) بالاسم نفسه، وهي التي يراها
// الاستعلام أولاً على المحركين. فلا قيد ولا فهرس فريد ولا مفتاح أجنبي يمنع زرع ما تمنعه القاعدة اليوم
// وقد تحمله قاعدة قديمة. والمنادي يجري كل ذلك داخل معاملة تُلغى.

/// مستندات اليوم المصغّر التي تُزرع فيها المخالفات.
class PlantTargets {
  const PlantTargets({
    required this.saleWithReturn,
    required this.returnedProduct,
    required this.returnedTotal,
    required this.returnedTax,
    required this.plainSale,
    required this.plainSaleTotal,
    required this.returnDocument,
    required this.customer,
    required this.customerReceipt,
    required this.shift,
  });

  /// بيع نقدي أُرجعت منه قطعة واحدة بلا مستند مرتجع.
  final int saleWithReturn;
  final int returnedProduct;
  final double returnedTotal, returnedTax;

  /// بيع نقدي لم يُرجع منه شيء.
  final int plainSale;
  final double plainSaleTotal;

  /// مستند مرتجع بلا فاتورة أصل.
  final int returnDocument;

  /// عميل آجل، وسند قبض منه (رقم صف الخزنة).
  final int customer, customerReceipt;

  /// وردية مقفلة بفرق.
  final int shift;
}

class CertPlant {
  const CertPlant(this.part, this.what, this.tables, this.statements, {this.key});
  final String part;
  final String what;

  /// الجداول التي تُحجب بنسخ مؤقتة قبل الزرع.
  final List<String> tables;
  final List<String> statements;

  /// المفتاح المتوقع كاملاً حين يُعرف؛ وإلا يكفي الجزء.
  final String? key;

  List<String> script({required bool pg}) => [
        for (final t in tables) 'CREATE TEMP TABLE $t AS SELECT * FROM ${pg ? 'public' : 'main'}.$t',
        ...statements,
      ];
}

List<CertPlant> certPlants(PlantTargets d) {
  final sale = d.plainSale, back = d.saleWithReturn, doc = d.returnDocument;
  String entry(String types, int ref) =>
      "(SELECT MIN(id) FROM journal_entries WHERE reference_type IN ($types) AND reference_id = $ref)";
  String lineOf(String types, int ref, String accountFilter) => '''
(SELECT MIN(l.id) FROM journal_entry_lines l JOIN accounts a ON a.id = l.account_id
 WHERE l.entry_id = ${entry(types, ref)} AND $accountFilter)''';
  const sales = "'sale', 'sales_invoice'";
  const revenue = "a.account_type = 'revenue'";
  String link(int orig) => "UPDATE sales_invoices SET original_invoice_id = NULL, notes = 'Return for invoice #$orig|gid:' "
      '|| (SELECT o.global_id FROM sales_invoices o WHERE o.id = $orig) WHERE id = $doc';

  return [
    CertPlant('C01a', 'فلس زائد في سطر قيد البيع', ['journal_entry_lines'],
        ['UPDATE journal_entry_lines SET debit = debit + 0.001 WHERE id = ${lineOf(sales, sale, 'l.debit > 0')}']),
    CertPlant('C01b', 'سطر فقد قيده', ['journal_entry_lines'],
        ['UPDATE journal_entry_lines SET entry_id = -1 WHERE id = ${lineOf(sales, sale, 'l.debit > 0')}']),
    CertPlant('C02a', 'فلس زائد في الميزان', ['journal_entry_lines'],
        ['UPDATE journal_entry_lines SET credit = credit + 0.001 WHERE id = ${lineOf(sales, sale, 'l.credit > 0')}'],
        key: 'C02a:total'),
    const CertPlant('C03a', 'رصيد حساب مخزَّن بفلس زائد', ['accounts'],
        ["UPDATE accounts SET balance = balance + 0.001 WHERE code = '4121'"],
        key: 'C03a:account=4121'),
    const CertPlant('C04a', 'رصيد صندوق بفلس زائد', ['safes'],
        ['UPDATE safes SET balance = balance + 0.001 WHERE id = (SELECT MIN(id) FROM safes WHERE deleted_at IS NULL)']),
    CertPlant('C05a', 'فاتورة بلا قيد', ['journal_entries'],
        ['UPDATE journal_entries SET is_posted = FALSE WHERE id = ${entry(sales, sale)}'],
        key: 'C05a:invoice=$sale'),
    CertPlant('C05a', 'فاتورة بقيدين', ['journal_entries'],
        ['INSERT INTO journal_entries SELECT * FROM journal_entries WHERE id = ${entry(sales, sale)}'],
        key: 'C05a:invoice=$sale'),
    CertPlant('C05b', 'مستند مرتجع بلا قيد', ['journal_entries'],
        ["UPDATE journal_entries SET is_posted = FALSE WHERE id = ${entry("'sales_return'", doc)}"],
        key: 'C05b:return=$doc'),
    CertPlant('C06a', 'إجمالي الفاتورة بفلس زائد', ['sales_invoices'],
        ['UPDATE sales_invoices SET total = total + 0.001 WHERE id = $sale'],
        key: 'C06a:invoice=$sale'),
    CertPlant('C06b', 'سطر فاتورة بفلس زائد', ['sales_invoice_items'], [
      'UPDATE sales_invoice_items SET total = total + 0.001'
          ' WHERE id = (SELECT MIN(id) FROM sales_invoice_items WHERE invoice_id = $sale)',
    ], key: 'C06b:invoice=$sale'),
    CertPlant('C06c', 'ضريبة سطر بفلس زائد', ['sales_invoice_items'], [
      'UPDATE sales_invoice_items SET tax_amount = tax_amount + 0.001'
          ' WHERE id = (SELECT MIN(id) FROM sales_invoice_items WHERE invoice_id = $sale)',
    ], key: 'C06c:invoice=$sale'),
    CertPlant('C06d', 'فاتورة فقدت سطورها', ['sales_invoice_items'],
        ['DELETE FROM sales_invoice_items WHERE invoice_id = $sale'],
        key: 'C06d:invoice=$sale'),
    CertPlant('C07a', 'رصيد صنف بجزء من ألف زائد', ['products'],
        ['UPDATE products SET current_stock = current_stock + 0.001 WHERE id = ${d.returnedProduct}'],
        key: 'C07a:product=${d.returnedProduct}'),
    CertPlant('C07b', 'كمية انتقلت بين مستودعين بلا حركة', ['inventory_balances'], [
      'UPDATE inventory_balances SET warehouse_id = 999999 WHERE product_id = ${d.returnedProduct}',
    ], key: 'C07b:product=${d.returnedProduct}/warehouse=999999'),
    CertPlant('C08a', 'تكلفة حركة قطعة بفلس زائد', ['stock_movements'], [
      'UPDATE stock_movements SET unit_cost = unit_cost + 0.001 / ABS(quantity)'
          ' WHERE id = (SELECT MIN(id) FROM stock_movements WHERE product_id = ${d.returnedProduct})',
    ], key: 'C08a:inventory'),
    CertPlant('C08b', 'فلس في «بضاعة بالطريق» بلا تحويل', ['journal_entry_lines'], [
      "UPDATE journal_entry_lines SET debit = 0.001, credit = 0, account_id = (SELECT id FROM accounts WHERE code = '1138')"
          ' WHERE id = ${lineOf(sales, sale, 'l.credit > 0')}',
    ], key: 'C08b:transit'),
    CertPlant('C09a', 'بطاقة العميل بفلس زائد', ['parties'],
        ['UPDATE parties SET balance = balance + 0.001 WHERE id = ${d.customer}'],
        key: 'C09a:party=${d.customer}'),
    CertPlant('C09b', 'عميل فقد حسابه وله رصيد', ['parties'],
        ['UPDATE parties SET account_id = NULL WHERE id = ${d.customer}'],
        key: 'C09b:party=${d.customer}'),
    CertPlant('C10a', 'سند قبض بفلس زائد عن أثره', ['safe_transactions'],
        ['UPDATE safe_transactions SET amount = amount + 0.001 WHERE id = ${d.customerReceipt}'],
        key: 'C10a:party=${d.customer}'),
    CertPlant('C11a', 'ضريبة الفاتورة بفلس زائد عن قيدها', ['sales_invoices'],
        ['UPDATE sales_invoices SET tax = tax + 0.001 WHERE id = $sale'],
        key: 'C11a:invoice=$sale'),
    CertPlant('C11b', 'ضريبة مستند المرتجع بفلس زائد', ['sales_invoices'],
        ['UPDATE sales_invoices SET tax = tax + 0.001 WHERE id = $doc'],
        key: 'C11b:return=$doc'),
    const CertPlant('C11c', 'ضريبة الشراء بفلس زائد', ['purchase_invoices'],
        ['UPDATE purchase_invoices SET tax = tax + 0.001']),
    const CertPlant('C11d', 'ضريبة مرتجع الشراء بفلس زائد', ['purchase_returns'],
        ['UPDATE purchase_returns SET tax = tax + 0.001']),
    CertPlant('C11e', 'ضريبة مُرجعة تزيد فلساً عن ضريبة الفاتورة', ['sales_invoices'],
        ['UPDATE sales_invoices SET tax = ${d.returnedTax} - 0.001 WHERE id = $back'],
        key: 'C11e:invoice=$back'),
    CertPlant('C12a', 'مرتجع بلا مستند يزيد فلساً عن الفاتورة', ['sales_invoices'],
        ['UPDATE sales_invoices SET total = ${d.returnedTotal} - 0.001 WHERE id = $back'],
        key: 'C12a:invoice=$back'),
    CertPlant('C12a', 'مستند مرتجع مربوط بالمعرّف يزيد فلساً عن الفاتورة', ['sales_invoices'],
        [link(sale), 'UPDATE sales_invoices SET total = ${d.plainSaleTotal} + 0.001 WHERE id = $doc'],
        key: 'C12a:invoice=$sale'),
    CertPlant('C12a', 'مستند مرتجع مربوط بالعمود يزيد فلساً عن الفاتورة', ['sales_invoices'], [
      'UPDATE sales_invoices SET original_invoice_id = $sale, total = ${d.plainSaleTotal} + 0.001 WHERE id = $doc',
    ], key: 'C12a:invoice=$sale'),
    CertPlant('C12a', 'مستند مرتجع مربوط بالرقم في الملاحظة يزيد فلساً عن الفاتورة', ['sales_invoices'], [
      "UPDATE sales_invoices SET original_invoice_id = NULL, notes = 'Return for invoice #$sale', "
          'total = ${d.plainSaleTotal} + 0.001 WHERE id = $doc',
    ], key: 'C12a:invoice=$sale'),
    CertPlant('C12b', 'كمية مرتجعة تزيد جزءاً من ألف عن المباعة', ['sales_invoice_items'], [
      'UPDATE sales_invoice_items SET quantity = 0.999'
          ' WHERE invoice_id = $back AND product_id = ${d.returnedProduct}',
    ], key: 'C12b:invoice=$back/product=${d.returnedProduct}'),
    CertPlant('C13a', 'رقم فاتورة مكرر', ['sales_invoices'], [
      'UPDATE sales_invoices SET invoice_number ='
          ' (SELECT s.invoice_number FROM sales_invoices s WHERE s.id = $back) WHERE id = $sale',
    ]),
    CertPlant('C13b', 'معرّف فاتورة مكرر', ['sales_invoices'], [
      'UPDATE sales_invoices SET global_id = (SELECT s.global_id FROM sales_invoices s WHERE s.id = $back) WHERE id = $sale',
    ]),
    const CertPlant('C13c', 'رقم فاتورة شراء مكرر', ['purchase_invoices'],
        ['INSERT INTO purchase_invoices SELECT * FROM purchase_invoices']),
    const CertPlant('C13d', 'معرّف فاتورة شراء مكرر', ['purchase_invoices'],
        ['INSERT INTO purchase_invoices SELECT * FROM purchase_invoices']),
    const CertPlant('C14a', 'ورديتان مفتوحتان لمستخدم واحد', ['shifts'],
        ["UPDATE shifts SET status = 'open'", 'INSERT INTO shifts SELECT * FROM shifts']),
    CertPlant('C15a', 'فرق وردية بفلس زائد', ['shifts'],
        ['UPDATE shifts SET variance = variance + 0.001 WHERE id = ${d.shift}'],
        key: 'C15a:shift=${d.shift}'),
    CertPlant('C15b', 'متوقع وردية بفلس زائد', ['shifts'], [
      'UPDATE shifts SET expected_cash = expected_cash + 0.001, actual_cash = actual_cash + 0.001 WHERE id = ${d.shift}',
    ], key: 'C15b:shift=${d.shift}'),
    CertPlant('C15c', 'فرق رُحّل ناقصاً فلساً', ['shifts'], [
      'UPDATE shifts SET variance = variance - 0.001, actual_cash = actual_cash - 0.001 WHERE id = ${d.shift}',
    ], key: 'C15c:shift=${d.shift}'),
    const CertPlant('C15d', 'وردية بلا صندوق مخصَّص', ['account_access_rules'], ['DELETE FROM account_access_rules']),
    CertPlant('C16a', 'دفعات الطاولة ناقصة فلساً', ['sales_invoices', 'table_order_payments'], [
      "UPDATE sales_invoices SET sale_type = 'table' WHERE id = $sale",
      'INSERT INTO table_order_payments (id, table_order_id, invoice_id, amount, status)'
          " VALUES (999001, 1, $sale, ${d.plainSaleTotal} - 0.001, 'settled')",
    ], key: 'C16a:invoice=$sale'),
    const CertPlant('C16b', 'حجز دفعة عالق', ['table_order_payments'], [
      "INSERT INTO table_order_payments (id, table_order_id, amount, status) VALUES (999001, 1, 5, 'pending')",
    ], key: 'C16b:payment=999001'),
    const CertPlant('C17a', 'بيع معلّق في الطابور', ['sync_outbox'], [
      'INSERT INTO sync_outbox (id, table_name, record_id, operation, payload, status, attempts)'
          " VALUES (999001, 'sales_invoices', '1', 'insert', '{}', 'failed', 3)",
    ], key: 'C17a:failed/sales_invoices'),
    const CertPlant('C17b', 'رسالة ميتة بلا تفسير', ['sync_outbox'], [
      'INSERT INTO sync_outbox (id, table_name, record_id, operation, payload, status, attempts)'
          " VALUES (999001, 'sales_invoices', '1', 'insert', '{}', 'dead_letter', 9)",
    ], key: 'C17b:outbox=999001'),
    const CertPlant('C19a', 'حساب المبيعات صار تجميعياً', ['accounts'],
        ["UPDATE accounts SET account_nature = 'view' WHERE code = '4121'"]),
    const CertPlant('C20a', 'قيود كُتبت بعد إقفال شهرها', ['accounting_periods'], [
      'INSERT INTO accounting_periods (id, fiscal_year_id, name, month, year, start_date, end_date, is_closed, closed_at)'
          " VALUES (999001, 1, 'مزروع', 1, 2000, 0, 9999999999, TRUE, 1)",
    ]),
    const CertPlant('C20b', 'قيود كُتبت بعد إقفال سنتها', ['fiscal_years'], [
      'INSERT INTO fiscal_years (id, name, start_date, end_date, is_closed, closed_at)'
          " VALUES (999001, 'مزروعة', 0, 9999999999, TRUE, 1)",
    ]),
    const CertPlant('C20c', 'سنة مقفلة بلا وقت إقفال', ['fiscal_years'], [
      'INSERT INTO fiscal_years (id, name, start_date, end_date, is_closed)'
          " VALUES (999001, 'مزروعة', 0, 9999999999, TRUE)",
    ]),
    CertPlant('C21a', 'سطر إيراد بلا مركز تكلفة', ['journal_entry_lines'],
        ['UPDATE journal_entry_lines SET cost_center_id = NULL WHERE id = ${lineOf(sales, sale, revenue)}']),
    CertPlant('C21b', 'سطر على مركز محذوف', ['journal_entry_lines'],
        ['UPDATE journal_entry_lines SET cost_center_id = -5 WHERE id = ${lineOf(sales, sale, revenue)}']),
    CertPlant('C22a', 'إيراد القيد ناقص فلساً عن الفاتورة', ['journal_entry_lines'],
        ['UPDATE journal_entry_lines SET credit = credit - 0.001 WHERE id = ${lineOf(sales, sale, revenue)}'],
        key: 'C22a:invoice=$sale'),
    CertPlant('C22b', 'مردودات القيد ناقصة فلساً عن المستند', ['journal_entry_lines'], [
      "UPDATE journal_entry_lines SET debit = debit - 0.001 WHERE id = ${lineOf("'sales_return'", doc, "a.code = '4211'")}",
    ], key: 'C22b:return=$doc'),
    CertPlant('C22c', 'قيد يدوي على حساب المبيعات', ['journal_entries'],
        ["UPDATE journal_entries SET reference_type = 'manual' WHERE id = ${entry(sales, sale)}"]),
    const CertPlant('C23a', 'العميل النقدي عليه فلس', ['parties'], [
      "UPDATE parties SET balance = balance + 0.001 WHERE system_role = 'cash_customer'",
    ]),
    CertPlant('C23b', 'فاتورة نقدية مقبوضها ناقص فلساً', ['sales_invoices'],
        ['UPDATE sales_invoices SET paid = paid - 0.001 WHERE id = $sale'],
        key: 'C23b:invoice=$sale'),
  ];
}
