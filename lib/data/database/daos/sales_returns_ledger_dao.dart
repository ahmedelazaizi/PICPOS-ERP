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

/// ب4: صافي تكلفة الإضافات المرتبطة التي حرّكها سطرُ المستند `si` (بيعاً أو
/// مستندَ مرتجع)، موجبةً.
const String _lineAddOnCostSql = 'ABS(COALESCE((SELECT SUM(am.quantity * '
    'am.unit_cost) FROM stock_movements am '
    'WHERE am.source_line_global_id = si.global_id '
    "AND am.reference_type = 'sales_invoice' "
    'AND am.reference_id = si.invoice_id AND am.deleted_at IS NULL), 0))';

/// تكلفةُ سطر البيع `si` كما قيّدها الأستاذ (`saleCogsByPurpose`): موادُّ
/// الوصفة من `sale_bom_consumptions` إن وُجدت، وإلا تكلفةُ السطر المجمَّدة،
/// ومعها تكلفةُ إضافاته المرتبطة.
/// صفوفُ الاستهلاك المعكوسةُ بمرتجعٍ تبقى: المرتجعُ يُطرح مستقلاً بتاريخه.
const String _saleLineCostSql = '(COALESCE((SELECT SUM(bc.consumed_qty * '
    'bc.unit_cost_at_sale) FROM sale_bom_consumptions bc '
    'WHERE bc.sale_invoice_id = si.invoice_id '
    'AND bc.sale_invoice_item_id = si.id), '
    'si.quantity * si.quantity_in_base * si.cost_price) + $_lineAddOnCostSql)';

/// معاملُ توزيع خصم رأس الفاتورة `inv` على سطورها بنسبة صافي كلِّ سطر.
const String _headerDiscountFactorSql = 'CASE WHEN inv.discount > 0 THEN '
    'COALESCE((SELECT CASE WHEN SUM(x.total - x.tax_amount) > 0 AND '
    'SUM(x.total - x.tax_amount) > inv.total - inv.tax - inv.delivery_fee '
    'THEN (inv.total - inv.tax - inv.delivery_fee) '
    '/ SUM(x.total - x.tax_amount) ELSE 1 END '
    'FROM sales_invoice_items x WHERE x.invoice_id = inv.id), 1) ELSE 1 END';

/// ربعُ الساعة (أصغرُ وحدةِ إزاحةٍ زمنية): يُجمَّع به في SQL ثم يُنسب اليومُ
/// والشهرُ في Dart بتوقيت الجهاز. `to_timestamp` على PostgreSQL يقرأ بـUTC
/// فينسب بيعَ 01:30 لليوم السابق.
String _quarterHourSql(String col) => '($col - ($col % 900))';

String _localDayKey(Object? epochSeconds) {
  final d = DateTime.fromMillisecondsSinceEpoch(
      (epochSeconds as num).toInt() * 1000);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

double _num(Object? v) => (v as num?)?.toDouble() ?? 0.0;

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
  /// والإلغاءُ و«العكس» يُنقصان كلَّ رقمٍ بتاريخهما؛ فالمستندُ الملغى يبقى هنا.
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
        : 'AND je.invoice_id IN (SELECT inv.id FROM sales_invoices inv '
            "WHERE (inv.is_deleted = ${sqlBool(false)} OR inv.sale_type = 'return') "
            '$invoiceScopeSql)';
    final row = await customSelect(
      'SELECT '
      "COALESCE(SUM(CASE WHEN je.kind = 'sales_return' AND a.code = ? "
      'THEN jel.debit - jel.credit ELSE 0 END), 0) AS revenue, '
      "COALESCE(SUM(CASE WHEN je.kind = 'sales_return' AND a.code = ? "
      'THEN jel.credit - jel.debit ELSE 0 END), 0) AS cogs, '
      "COALESCE(SUM(CASE WHEN je.kind = 'sales_return_damaged' "
      'AND a.code = ? THEN jel.debit - jel.credit ELSE 0 END), 0) AS damaged '
      'FROM ($_returnEntriesSql) je '
      'JOIN journal_entry_lines jel ON jel.entry_id = je.id '
      'JOIN accounts a ON a.id = jel.account_id '
      'WHERE je.is_deleted = ${sqlBool(false)} AND je.is_posted = ${sqlBool(true)} '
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
  /// والمرتجعُ الملغى أو المعكوس محسومٌ هنا كما في
  /// [getReturnedAmountsForInvoices]: التقريرُ يطرح التكلفةَ والإيرادَ
  /// **لنفس الأحداث**. فاتورةٌ رُدّ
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
        "WHERE je.kind = 'sales_return' "
        'AND je.is_deleted = ${sqlBool(false)} '
        'AND je.is_posted = ${sqlBool(true)}';
    final codes = [Variable<String>(cogsCode), Variable<String>(vatCode)];

    final direct = await customSelect(
      'SELECT je.invoice_id AS orig_id, $sums '
      'FROM ($_returnEntriesSql) je $lineJoin '
      'AND je.invoice_id IN ($ph) GROUP BY je.invoice_id',
      variables: [...codes, ...ids],
      readsFrom: {journalEntries, journalEntryLines, accounts},
    ).get();
    final viaDocs = await customSelect(
      'SELECT link.orig_id AS orig_id, $sums '
      'FROM ($_salesReturnDocLinkSql) link '
      'JOIN ($_returnEntriesSql) je ON je.invoice_id = link.doc_id $lineJoin '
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

/// السلاسلُ والمجاميعُ **الصافيةُ** من المرتجعات بتاريخها.
extension SalesNettingDao on AppDatabase {
  /// مرتجعاتُ الفترة: ما رُدّ من الخزينة بلا مستند، ومستنداتُ
  /// `sale_type='return'`؛ والملغى منها سالبٌ بتاريخ إلغائه. [scope] شرطٌ على
  /// `sales_invoices inv`.
  Future<List<({Object? at, double gross, double exTax})>> _returnEvents(
      DateTime from, DateTime to, String scope, List<Variable> vars) async {
    final live = 'AND inv.is_deleted = 0'
        "${SalesAnalyticsDao(this)._voidedExclusion('inv')}";
    final rows = await customSelect(
      'SELECT st.created_at AS happened_at, ${_formRefundNetSql('st.')} AS gross, '
      '(${_formRefundNetSql('st.')}) * CASE WHEN inv.total > 0 '
      'THEN (inv.total - inv.tax) / inv.total ELSE 1 END AS ex_tax '
      'FROM safe_transactions st '
      'JOIN sales_invoices inv ON inv.id = st.reference_id '
      'WHERE st.reference_type IN $_formRefundTypesSql AND st.deleted_at IS NULL '
      'AND st.created_at BETWEEN ? AND ? $live $scope '
      'UNION ALL '
      'SELECT inv.event_at, inv.event_sign * inv.total, '
      'inv.event_sign * (inv.total - inv.tax) FROM ($_returnDocEventsSql) inv '
      'WHERE inv.event_at BETWEEN ? AND ? $scope',
      variables: [
        dateVar(from), dateVar(to), ...vars, //
        dateVar(from), dateVar(to), ...vars,
      ],
      readsFrom: {safeTransactions, salesInvoices},
    ).get();
    return [
      for (final r in rows)
        (
          at: r.data['happened_at'],
          gross: _num(r.data['gross']),
          exTax: _num(r.data['ex_tax']),
        ),
    ];
  }

  /// سطورُ البيع (`product_id, qty, net, cost`) ناقصَ سطورِ المرتجعات: مستنداتٍ
  /// مربوطةً بأصلها، أو حركاتِ مخزونٍ لمرتجعٍ بلا مستند؛ والإلغاءُ يعيد ما طرحه
  /// المرتجعُ بتاريخ الإلغاء. كلُّ فرعٍ من الثلاثة
  /// يربط `من، إلى` ثم متغيّراتِ [filters].
  String _netSaleLines(String filters) {
    final live = "AND inv.is_deleted = 0${SalesAnalyticsDao(this)._voidedExclusion('inv')}";
    const share = 'ABS(m.quantity) / s.qty_base';
    // الإلغاءُ عكسُ المرتجع، وإعادةُ الهدر عكسُ الهدر.
    const sign = "(CASE WHEN m.reference_type = 'return_cancel' THEN 1 ELSE -1 END)";
    return '''
      SELECT si.product_id AS product_id, si.quantity AS qty,
             (si.total - si.tax_amount) * $_headerDiscountFactorSql AS net,
             $_saleLineCostSql AS cost
      FROM sales_invoice_items si
      JOIN sales_invoices inv ON si.invoice_id = inv.id
      WHERE inv.invoice_date BETWEEN ? AND ?
        $live${SalesAnalyticsDao(this)._saleReturnExclusion('inv')} $filters
      UNION ALL
      SELECT si.product_id, -inv.event_sign * si.quantity,
             -inv.event_sign * (si.total - si.tax_amount),
             CASE WHEN EXISTS (SELECT 1 FROM stock_movements w
                 WHERE w.reference_type = 'sales_return_damaged'
                   AND w.reference_id = inv.id
                   AND w.product_id = si.product_id) THEN 0
                   ELSE -inv.event_sign * si.quantity * si.quantity_in_base
                     * si.cost_price
                     - inv.event_sign * $_lineAddOnCostSql END
      FROM sales_invoice_items si
      JOIN ($_returnDocEventsSql) inv ON si.invoice_id = inv.id
      WHERE inv.event_at BETWEEN ? AND ?
        AND (inv.original_invoice_id IS NOT NULL
             OR inv.notes LIKE 'Return for invoice #%')
        $filters
      UNION ALL
      SELECT s.product_id,
             CASE WHEN m.source_line_global_id IS NULL
                   AND m.movement_type IN ('return', 'return_cancel')
                  THEN $sign * ($share) * s.qty ELSE 0 END,
             CASE WHEN m.source_line_global_id IS NULL
                   AND m.movement_type IN ('return', 'return_cancel')
                  THEN $sign * ($share) * s.net ELSE 0 END,
             CASE WHEN m.source_line_global_id IS NOT NULL
                  THEN (CASE WHEN m.movement_type IN ('return', 'return_cancel')
                             THEN $sign ELSE -$sign END)
                    * ABS(m.quantity) * m.unit_cost
                  WHEN m.movement_type IN ('return', 'return_cancel')
                  THEN $sign * ABS(m.quantity)
                    * COALESCE(m.unit_cost, s.cost / s.qty_base)
                  ELSE -$sign * ($share) * s.cost END
      FROM stock_movements m
      JOIN sales_invoices inv ON inv.id = m.reference_id
      JOIN (SELECT si.invoice_id, si.product_id, SUM(si.quantity) AS qty,
                   SUM(si.quantity * si.quantity_in_base) AS qty_base,
                   SUM((si.total - si.tax_amount) * $_headerDiscountFactorSql) AS net,
                   SUM($_saleLineCostSql) AS cost
            FROM sales_invoice_items si
            JOIN sales_invoices inv ON si.invoice_id = inv.id
            WHERE si.invoice_id IN (SELECT reference_id FROM stock_movements
                WHERE reference_type = 'sales_return')
            GROUP BY si.invoice_id, si.product_id) s
        ON s.invoice_id = m.reference_id AND s.product_id = COALESCE(
          (SELECT x.product_id FROM sales_invoice_items x
            WHERE x.global_id = m.source_line_global_id
              AND x.invoice_id = m.reference_id LIMIT 1), m.product_id)
      WHERE ((m.reference_type = 'sales_return' AND m.movement_type = 'return')
             OR m.reference_type = 'sales_return_damaged'
             OR (m.reference_type = 'return_cancel'
                 AND m.movement_type IN ('return_cancel', 'waste')))
        AND s.qty_base > 0 AND m.created_at BETWEEN ? AND ?
        $live${SalesAnalyticsDao(this)._saleReturnExclusion('inv')}
        AND inv.id NOT IN (SELECT link.orig_id FROM ($_salesReturnDocLinkSql) link
            WHERE link.orig_id IS NOT NULL)
        $filters
    ''';
  }

  /// مبيعاتُ الفرع صافيةً من مرتجعات الفترة. الفرعُ من صفّ الفاتورة، ولصفٍّ بلا
  /// فرعٍ من مخزنه (كلِّ مخازن الفرع لا الافتراضيِّ وحدَه). الطرفان شاملان.
  Future<BranchSalesSummary> getBranchSalesSummary(
    int branchId, {
    DateTime? from,
    DateTime? to,
  }) async {
    final start = from ?? DateTime(2000);
    final end = to ?? DateTime.now().add(const Duration(days: 1));
    const scope = 'AND (inv.branch_id = ? OR (inv.branch_id IS NULL AND '
        'inv.warehouse_id IN (SELECT id FROM warehouses WHERE branch_id = ?)))';
    final vars = <Variable>[
      Variable<int>(branchId),
      Variable<int>(branchId),
    ];
    final where = 'inv.invoice_date BETWEEN ? AND ? AND inv.is_deleted = 0'
        "${SalesAnalyticsDao(this)._voidedExclusion('inv')}${SalesAnalyticsDao(this)._saleReturnExclusion('inv')} "
        '$scope';
    final bound = [dateVar(start), dateVar(end), ...vars];
    final head = await customSelect(
      'SELECT COUNT(*) AS cnt, COALESCE(SUM(inv.total), 0) AS gross, '
      'COALESCE(SUM(inv.total - inv.tax), 0) AS ex_tax '
      'FROM sales_invoices inv WHERE $where',
      variables: bound,
      readsFrom: {salesInvoices, warehouses},
    ).getSingle();
    final cost = await customSelect(
      'SELECT COALESCE(SUM($_saleLineCostSql), 0) AS cost '
      'FROM sales_invoice_items si '
      'JOIN sales_invoices inv ON inv.id = si.invoice_id WHERE $where',
      variables: bound,
      readsFrom: {salesInvoiceItems, salesInvoices, saleBomConsumptions},
    ).getSingle();
    var returned = 0.0;
    var returnedExTax = 0.0;
    for (final r in await _returnEvents(start, end, scope, vars)) {
      returned += r.gross;
      returnedExTax += r.exTax;
    }
    final ledger = await getReturnsLedgerForPeriod(
      start: start,
      endExclusive: end.add(const Duration(seconds: 1)),
      invoiceScopeSql: scope,
      scopeVars: vars,
    );
    final gross = _num(head.data['gross']);
    final netCost = _num(cost.data['cost']) - ledger.cogs + ledger.damaged;
    return BranchSalesSummary(
      branchId: branchId,
      grossSales: FinancialUtils.round(gross),
      totalSales: FinancialUtils.round(gross - returned),
      totalProfit: FinancialUtils.round(
          _num(head.data['ex_tax']) - returnedExTax - netCost),
      invoiceCount: (head.data['cnt'] as num?)?.toInt() ?? 0,
      period: from != null && to != null
          ? BranchDateRange(start: from, end: to)
          : null,
    );
  }

  /// Daily gross sales for a date range, keyed by the **local** day.
  Future<List<DailySalesSummaryRow>> getDailySalesForRange({
    required DateTime from,
    required DateTime to,
    int? costCenterId,
    List<int>? warehouseIds,
    Set<int>? allowedBranchIds,
  }) async {
    final s = await _periodScope(costCenterId, warehouseIds, allowedBranchIds);
    final rows = await customSelect(
      'SELECT ${_quarterHourSql('inv.invoice_date')} AS bucket, '
      'SUM(inv.total) AS daily_total FROM sales_invoices inv '
      'WHERE inv.invoice_date BETWEEN ? AND ? AND inv.is_deleted = 0'
      "${SalesAnalyticsDao(this)._voidedExclusion('inv')}${SalesAnalyticsDao(this)._saleReturnExclusion('inv')} "
      '${s.filter} GROUP BY bucket ORDER BY bucket',
      variables: [dateVar(from), dateVar(to), ...s.vars],
      readsFrom: {salesInvoices},
    ).get();
    final days = <String, double>{};
    for (final r in rows) {
      final day = _localDayKey(r.data['bucket']);
      days[day] = (days[day] ?? 0) + _num(r.data['daily_total']);
    }
    return [
      for (final e in days.entries)
        DailySalesSummaryRow(date: e.key, total: e.value),
    ];
  }

  /// حصرُ مركز التكلفة والمخزن والفرع على الاسم المستعار `inv`.
  Future<({String filter, List<Variable> vars})> _periodScope(int? costCenterId,
      List<int>? warehouseIds, Set<int>? allowedBranchIds) async {
    final cc =
        await SalesAnalyticsDao(this)._buildCostCenterFilter(costCenterId, tableAlias: 'inv');
    final az = SalesAnalyticsDao(this)._buildAuthScopeFilter(allowedBranchIds, tableAlias: 'inv');
    var wh = '';
    final whVars = <Variable>[];
    if (warehouseIds != null) {
      if (warehouseIds.isEmpty) {
        wh = 'AND 1 = 0';
      } else {
        wh = 'AND inv.warehouse_id IN '
            '(${warehouseIds.map((_) => '?').join(', ')})';
        whVars.addAll(warehouseIds.map((id) => Variable<int>(id)));
      }
    }
    return (
      filter: '${cc.filter} $wh${az.filter}',
      vars: [...cc.vars, ...whVars, ...az.vars],
    );
  }

  /// السلسلةُ الشهريّةُ لمؤشّرات الأداء، مفاتيحُها: `ym` · `net_sales` (شاملَ
  /// الضريبة) · `net_sales_ex_tax` (أساسُ الهامش) · `invoice_count` · `cogs` ·
  /// `expenses`.
  ///
  /// المبيعاتُ والتكلفةُ **صافيتان من مرتجعات الشهر** كبطاقة المؤشّر. وتُقرأ
  /// المبيعاتُ من رأس الفاتورة والتكلفةُ من سطورها باستعلامَين: ضمُّهما يكرّر
  /// الإجماليَّ بعدد البنود. والمصروفُ بنطاق الفرع ومركز التكلفة نفسِه، بلا
  /// ترشيحِ `status` (أثرُ مراجعةٍ؛ القيدُ مرحَّلٌ عند التسجيل).
  Future<List<Map<String, dynamic>>> getMonthlyPerformanceSeries({
    required DateTime from,
    required DateTime to,
    int? costCenterId,
    List<int>? warehouseIds,
    Set<int>? allowedBranchIds,
  }) async {
    final s = await _periodScope(costCenterId, warehouseIds, allowedBranchIds);
    final where = 'inv.invoice_date BETWEEN ? AND ? AND inv.is_deleted = 0'
        "${SalesAnalyticsDao(this)._voidedExclusion('inv')}${SalesAnalyticsDao(this)._saleReturnExclusion('inv')} "
        '${s.filter}';
    final bound = [dateVar(from), dateVar(to), ...s.vars];

    final byMonth = <String, Map<String, dynamic>>{};
    void add(String ym, String key, double value) {
      final slot = byMonth.putIfAbsent(
          ym,
          () => <String, dynamic>{
                'ym': ym,
                'net_sales': 0.0,
                'net_sales_ex_tax': 0.0,
                'invoice_count': 0,
                'cogs': 0.0,
                'expenses': 0.0,
              });
      slot[key] = key == 'invoice_count'
          ? (slot[key] as int) + value.toInt()
          : (slot[key] as double) + value;
    }

    String monthOf(Object? at) => _localDayKey(at).substring(0, 7);

    final heads = await customSelect(
      'SELECT ${_quarterHourSql('inv.invoice_date')} AS bucket, '
      'SUM(inv.total) AS net_sales, SUM(inv.total - inv.tax) AS ex_tax, '
      'COUNT(inv.id) AS cnt FROM sales_invoices inv WHERE $where '
      'GROUP BY bucket',
      variables: bound,
      readsFrom: {salesInvoices},
    ).get();
    for (final r in heads) {
      final ym = monthOf(r.data['bucket']);
      add(ym, 'net_sales', _num(r.data['net_sales']));
      add(ym, 'net_sales_ex_tax', _num(r.data['ex_tax']));
      add(ym, 'invoice_count', _num(r.data['cnt']));
    }

    final costs = await customSelect(
      'SELECT ${_quarterHourSql('inv.invoice_date')} AS bucket, '
      'SUM($_saleLineCostSql) AS cogs FROM sales_invoice_items si '
      'JOIN sales_invoices inv ON inv.id = si.invoice_id WHERE $where '
      'GROUP BY bucket',
      variables: bound,
      readsFrom: {salesInvoices, salesInvoiceItems, saleBomConsumptions},
    ).get();
    for (final r in costs) {
      add(monthOf(r.data['bucket']), 'cogs', _num(r.data['cogs']));
    }

    for (final r in await _returnEvents(from, to, s.filter, s.vars)) {
      final ym = monthOf(r.at);
      add(ym, 'net_sales', -r.gross);
      add(ym, 'net_sales_ex_tax', -r.exTax);
    }
    for (var m = DateTime(from.year, from.month);
        !m.isAfter(to);
        m = DateTime(m.year, m.month + 1)) {
      final next = DateTime(m.year, m.month + 1);
      final ledger = await getReturnsLedgerForPeriod(
        start: m.isBefore(from) ? from : m,
        endExclusive:
            next.isAfter(to) ? to.add(const Duration(seconds: 1)) : next,
        invoiceScopeSql: s.filter,
        scopeVars: s.vars,
      );
      final back = ledger.cogs - ledger.damaged;
      if (back != 0) {
        add(_localDayKey(m.millisecondsSinceEpoch ~/ 1000).substring(0, 7),
            'cogs', -back);
      }
    }

    final ccExp = await SalesAnalyticsDao(this)._buildCostCenterFilter(costCenterId,
        tableAlias: 'op_expenses');
    final azExp = SalesAnalyticsDao(this)._buildAuthScopeFilter(allowedBranchIds,
        tableAlias: 'op_expenses');
    final expenses = await customSelect(
      'SELECT ${_quarterHourSql('expense_date')} AS bucket, '
      'COALESCE(SUM(amount), 0) AS expenses FROM op_expenses '
      'WHERE expense_date BETWEEN ? AND ? ${ccExp.filter}${azExp.filter} '
      'GROUP BY bucket',
      variables: [dateVar(from), dateVar(to), ...ccExp.vars, ...azExp.vars],
      readsFrom: {opExpenses},
    ).get();
    for (final r in expenses) {
      add(monthOf(r.data['bucket']), 'expenses', _num(r.data['expenses']));
    }

    return byMonth.values.toList()
      ..sort((a, b) => (a['ym'] as String).compareTo(b['ym'] as String));
  }
}
