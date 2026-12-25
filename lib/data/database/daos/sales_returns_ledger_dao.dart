// ═══════════════════════════════════════════════════════════════════════════
// FS-16 — ما قيّده الأستاذُ فعلاً لمرتجعات فواتيرَ بعينها
// ═══════════════════════════════════════════════════════════════════════════
//
// تقريرُ المبيعات كان يقدّر تكلفةَ المرتجع تناسبياً من المبلغ المردود (شاملَ
// الضريبة)، فيخالف `5211` في الأستاذ: الربحُ ١٣٦٫٢٤١ مقابل ١٣٦٫٦٦٧ في دورة
// `fs_01`. والصحيحُ مسجَّلٌ أصلاً: قيدُ المرتجع
// (`autoPostSalesReturn`، ‏`reference_type='sales_return'`) يحمل سطرَ عكس
// التكلفة بتكلفة السطر المجمَّدة وقتَ البيع، وسطرَ عكس الضريبة.

part of '../database.dart';

/// الجزءُ المشترَك الوحيدُ الذي يربط مستندَ المرتجع (‏`sale_type='return'`)
/// بفاتورته الأصلية: `(doc_id, doc_total, doc_on_account, orig_id)`؛ عبر `original_invoice_id`
/// المحلّي أو رابط الملاحظة القديم (global ID أولاً ثمّ الرقم).
///
/// ⚠️ مصدرٌ واحدٌ لا نسختان: [SalesDao.getReturnedAmountsForInvoices] يجمع منه
/// المبلغَ المردود، و[SalesReturnsLedgerDao.getReturnLedgerAmountsForInvoices]
/// يقرأ قيودَ المستندات **نفسِها**. لو افترق الربطُ لطُرح ردٌّ من فاتورةٍ
/// وتكلفتُه من أخرى. الحلُّ بالمعرّف العالميّ أوّلاً ثمّ بالرقم (انظر
/// `return_original_link.dart`)، والمحذوفُ ناعماً خارجَه.
const String _salesReturnDocLinkSql = '''
SELECT r.id AS doc_id, r.total AS doc_total, r.on_account AS doc_on_account,
       COALESCE(orig.id, r.original_id, r.legacy_id) AS orig_id
FROM (
  SELECT id, total, original_invoice_id AS original_id,
    total - paid - COALESCE(rounding_adjustment, 0) AS on_account,
    CAST(SUBSTR(notes, INSTR(notes, '#') + 1) AS INTEGER) AS legacy_id,
    CASE WHEN INSTR(notes, '|gid:') > 0
         THEN SUBSTR(notes, INSTR(notes, '|gid:') + 5) END AS orig_gid
  FROM sales_invoices
  WHERE sale_type = 'return'
    AND (notes LIKE 'Return for invoice #%' OR original_invoice_id IS NOT NULL)
    AND is_deleted = 0
) r
LEFT JOIN sales_invoices orig ON orig.global_id = r.orig_gid
''';

extension SalesReturnsLedgerDao on AppDatabase {
  /// DEFECT-004 — أثرُ **مرتجعات الفترة** (بتاريخ قيد المرتجع) على ربح تقرير
  /// المبيعات، مقروءاً من الأستاذ بالتكلفة المجمَّدة وقتَ البيع:
  ///   * `revenue` = مدينُ حساب مردودات المبيعات (صافٍ بلا ضريبة).
  ///   * `cogs` = دائنُ حساب تكلفة البضاعة في قيد المرتجع (عكسُ التكلفة).
  ///   * `damaged` = مدينُ حساب عجز المخزون في قيد «إتلاف مرتجع تالف».
  /// فيكون الربحُ = (إيراد المبيعات − `revenue`) − (تكلفتها − `cogs` + `damaged`)،
  /// وهو ما تقوله قائمةُ الدخل. [invoiceScopeSql] شرطٌ على `sales_invoices inv`
  /// (فلاترُ المستخدم/المخزن/الدفع/الفرع) تُقيَّد به الفواتيرُ المرجعيةُ للقيود.
  Future<({double revenue, double cogs, double damaged})>
      getReturnsLedgerForPeriod({
    required DateTime start,
    required DateTime endExclusive,
    String invoiceScopeSql = '',
    List<Variable> scopeVars = const [],
  }) async {
    final returnsCode = await accountingDao.getMappedAccountCode(
      'sales_return',
      AccountingDao.accountPurposes['sales_return']!,
    );
    final cogsCode = await accountingDao.getMappedAccountCode(
      'cogs',
      AccountingDao.accountPurposes['cogs']!,
    );
    final shrinkCode = await accountingDao.getMappedAccountCode(
      'inventory_shrinkage',
      AccountingDao.accountPurposes['inventory_shrinkage']!,
    );
    final scope = invoiceScopeSql.isEmpty
        ? ''
        : 'AND je.reference_id IN (SELECT inv.id FROM sales_invoices inv '
            'WHERE inv.is_deleted = ${sqlBool(false)} $invoiceScopeSql)';
    final row = await customSelect(
      'SELECT '
      "COALESCE(SUM(CASE WHEN je.reference_type = 'sales_return' AND a.code = ? "
      'THEN jel.debit - jel.credit ELSE 0 END), 0) AS revenue, '
      "COALESCE(SUM(CASE WHEN je.reference_type = 'sales_return' AND a.code = ? "
      'THEN jel.credit - jel.debit ELSE 0 END), 0) AS cogs, '
      "COALESCE(SUM(CASE WHEN je.reference_type = 'sales_return_damaged' "
      'AND a.code = ? THEN jel.debit - jel.credit ELSE 0 END), 0) AS damaged '
      'FROM journal_entries je '
      'JOIN journal_entry_lines jel ON jel.entry_id = je.id '
      'JOIN accounts a ON a.id = jel.account_id '
      "WHERE je.reference_type IN ('sales_return', 'sales_return_damaged') "
      'AND je.is_deleted = ${sqlBool(false)} AND je.is_posted = ${sqlBool(true)} '
      'AND je.entry_date >= ? AND je.entry_date < ? $scope',
      variables: [
        Variable<String>(returnsCode),
        Variable<String>(cogsCode),
        Variable<String>(shrinkCode),
        dateVar(start),
        dateVar(endExclusive),
        ...scopeVars,
      ],
      readsFrom: {journalEntries, journalEntryLines, accounts, salesInvoices},
    ).getSingle();
    double d(String k) => (row.data[k] as num?)?.toDouble() ?? 0.0;
    return (revenue: d('revenue'), cogs: d('cogs'), damaged: d('damaged'));
  }

  /// `{معرّفُ الفاتورة الأصلية: (cogs, vat)}` كما قيّدها قيدُ المرتجع:
  /// `cogs` = دائنُ حساب تكلفة البضاعة المربوط، و`vat` = مدينُ حساب ضريبة
  /// المخرجات المربوط.
  ///
  /// يغطّي شكلَي المرتجع كما يغطّيهما [getReturnedAmountsForInvoices]:
  ///   * الشاشةُ المستقلّة: القيدُ مربوطٌ بالأصل مباشرةً (`reference_id`).
  ///   * مستندُ `sale_type='return'`: القيدُ مربوطٌ بالمستند، والمستندُ
  ///     بالأصل عبر [_salesReturnDocLinkSql].
  ///
  /// ولا يُحسم قيدُ الإلغاء (`return_cancel`) هنا عمداً: الطرفُ المقابلُ
  /// [getReturnedAmountsForInvoices] لا يحسمه أيضاً في الشكل المستقلّ،
  /// والتقريرُ يجب أن يطرح التكلفةَ والإيرادَ **لنفس الأحداث**. فاتورةٌ رُدّ
  /// عليها ولا قيدَ لها هنا (نسخةُ العميل قبل وصول القيد) تغيب عن الخريطة،
  /// فيعلّمها التقريرُ تقديريّةً بدل اختلاق رقم.
  Future<Map<int, ({double cogs, double vat})>>
      getReturnLedgerAmountsForInvoices(List<int> invoiceIds) async {
    if (invoiceIds.isEmpty) return const {};
    final cogsCode = await accountingDao.getMappedAccountCode(
      'cogs',
      AccountingDao.accountPurposes['cogs']!,
    );
    final vatCode = await accountingDao.getMappedAccountCode(
      'output_vat',
      AccountingDao.accountPurposes['output_vat']!,
    );
    final ph = List.filled(invoiceIds.length, '?').join(',');
    final ids = [for (final id in invoiceIds) Variable.withInt(id)];
    const sums = 'COALESCE(SUM(CASE WHEN a.code = ? '
        'THEN jel.credit - jel.debit ELSE 0 END), 0) AS cogs, '
        'COALESCE(SUM(CASE WHEN a.code = ? '
        'THEN jel.debit - jel.credit ELSE 0 END), 0) AS vat';
    final lineJoin = 'JOIN journal_entry_lines jel ON jel.entry_id = je.id '
        'JOIN accounts a ON a.id = jel.account_id '
        "WHERE je.reference_type = 'sales_return' "
        'AND je.is_deleted = ${sqlBool(false)} '
        'AND je.is_posted = ${sqlBool(true)}';
    final codes = [Variable<String>(cogsCode), Variable<String>(vatCode)];

    final direct = await customSelect(
      'SELECT je.reference_id AS orig_id, $sums '
      'FROM journal_entries je $lineJoin '
      'AND je.reference_id IN ($ph) GROUP BY je.reference_id',
      variables: [...codes, ...ids],
      readsFrom: {journalEntries, journalEntryLines, accounts},
    ).get();
    final viaDocs = await customSelect(
      'SELECT link.orig_id AS orig_id, $sums '
      'FROM ($_salesReturnDocLinkSql) link '
      'JOIN journal_entries je ON je.reference_id = link.doc_id $lineJoin '
      'AND link.orig_id IN ($ph) GROUP BY link.orig_id',
      variables: [...codes, ...ids],
      readsFrom: {salesInvoices, journalEntries, journalEntryLines, accounts},
    ).get();

    final out = <int, ({double cogs, double vat})>{};
    for (final row in [...direct, ...viaDocs]) {
      final id = (row.data['orig_id'] as num?)?.toInt();
      if (id == null) continue;
      final prev = out[id] ?? (cogs: 0.0, vat: 0.0);
      out[id] = (
        cogs: prev.cogs + ((row.data['cogs'] as num?)?.toDouble() ?? 0.0),
        vat: prev.vat + ((row.data['vat'] as num?)?.toDouble() ?? 0.0),
      );
    }
    return out;
  }

  /// مجموعُ ما خرج رداً **لا مقاصّةً** من الذمّة، على فواتير [scope]: مرتجعُ
  /// فاتورةٍ مقبوضةٍ يخرج نقداً فلا يُنقص ما على العميل. بلا هذا الحدّ تُظهر
  /// بطاقةُ «المتبقي» سالباً (−١٠٫٠٠٠) لبيعٍ نقديٍّ مسدَّدٍ رُدَّ منه ١٠٫٠٠٠؛
  /// وهو نفسُ `salesInvoiceNetRemaining` الذي يقرأ به صفُّ الجدول.
  Future<double> refundedIn(String scope, List<Variable> vars) async {
    final rows = await customSelect(
      'SELECT id, total, paid FROM sales_invoices WHERE $scope '
      "AND status IN ('returned', 'partial_return')",
      variables: vars,
      readsFrom: {salesInvoices},
    ).get();
    var sum = 0.0;
    for (var i = 0; i < rows.length; i += 400) {
      final end = i + 400 > rows.length ? rows.length : i + 400;
      final chunk = rows.sublist(i, end);
      final returned = await getReturnedAmountsForInvoices(
          [for (final r in chunk) (r.data['id'] as num).toInt()]);
      for (final r in chunk) {
        final ret = returned[(r.data['id'] as num).toInt()] ?? 0.0;
        final over = FinancialUtils.round((r.data['paid'] as num).toDouble() +
            ret -
            (r.data['total'] as num).toDouble());
        if (over > 0) sum += over < ret ? over : ret;
      }
    }
    return FinancialUtils.round(sum);
  }
}
