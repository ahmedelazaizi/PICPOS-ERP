// Purchase invoice totals computed in SQL over all matching rows.
part of '../database.dart';

extension PurchaseSummaryDao on AppDatabase {
  /// إجمالياتُ فواتير المشتريات في نافذةٍ ونطاقٍ — من SQL على **كلّ** الصفوف
  /// المطابِقة لا على الصفحة المحمَّلة.
  ///
  /// نظيرُ [getSalesInvoiceSummary]، وثلاثةُ فروقٍ **مقيسةٌ لا منسوخة**:
  ///
  /// ١. **عدّاداتُ الحالة من المتبقي المفتوح** ([countBySettlement]) كشارة الصفّ
  ///    ومرشِّح الشاشة، لا من عمود `status`.
  ///
  /// ٢. **[settlements]** (شرائحُ المرشِّح؛ فارغةٌ ⇒ الكلّ) تحصر المبالغَ
  ///    والعددَ، لا العدّادات. والملغاةُ والمسودةُ خارجَ الشرائح.
  ///
  /// ٣. **المرتجعاتُ تُنسَب لنافذةِ الفاتورة الأصليّة** لا لتاريخِ المرتجع —
  ///    بخلاف المبيعات. لأن `_applyFilters` يجمعها هكذا بالضبط
  ///    (‏`filtered.fold(… returnedAmounts[inv.id])`)، فلو نُسبت لتاريخِ
  ///    حدوثها لخالفت البطاقةُ مجموعَ الصفوفِ تحتها — وهو العطبُ عينُه الذي
  ///    عولج في جانب المبيعات.
  Future<PurchaseInvoiceSummary> getPurchaseInvoiceSummary({
    required DateTime from,
    required DateTime to,
    List<int>? warehouseIds,
    int? branchId,
    int? costCenterId,
    Set<String> settlements = const {},
  }) async {
    final start = DateTime(from.year, from.month, from.day);
    final endExclusive = DateTime(to.year, to.month, to.day + 1);
    final boolFalse = sqlBool(false);

    // يُبنى مرّتين — مرّةً للفواتير بلا بادئةٍ ومرّةً للمرتجعات ببادئة `pi.`
    // — والمتغيّراتُ تُملأ بنفس الترتيب في كلٍّ منهما.
    (String, List<Variable>) scopeFor(String p) {
      final vars = <Variable>[dateVar(start), dateVar(endExclusive)];
      var sql = '${p}is_deleted = $boolFalse '
          'AND ${p}invoice_date >= ? AND ${p}invoice_date < ?';
      if (warehouseIds != null) {
        if (warehouseIds.isEmpty) {
          sql += ' AND 1 = 0';
        } else {
          sql += ' AND ${p}warehouse_id IN '
              '(${warehouseIds.map((_) => '?').join(', ')})';
          vars.addAll(warehouseIds.map((id) => Variable<int>(id)));
        }
      }
      if (branchId != null) {
        // الشقُّ الثاني ليس زخرفاً: `_applyFilters` يقبل الصفَّ إذا طابق
        // `branch_id` **أو** كان مخزنُه تابعاً للفرع (صفوفٌ قديمةٌ سابقةٌ
        // لعمود L3 تحمل `NULL`). و`branch_id = ?` وحدَه كان سيُسقطها من
        // البطاقة وهي معروضةٌ في القائمة.
        sql += ' AND (${p}branch_id = ? OR (${p}branch_id IS NULL AND '
            '${p}warehouse_id IN '
            '(SELECT id FROM warehouses WHERE branch_id = ?)))';
        vars.add(Variable<int>(branchId));
        vars.add(Variable<int>(branchId));
      }
      if (costCenterId != null) {
        sql += ' AND ${p}cost_center_id = ?';
        vars.add(Variable<int>(costCenterId));
      }
      return (sql, vars);
    }

    final (invScope, invVars) = scopeFor('');
    String picked(String id) => settlements.isEmpty
        ? ''
        : settlementFilterSql(id, settlements, supplier: true);
    final shownScope = '$invScope${picked('id')}';
    final counts = await countBySettlement(invScope, invVars, supplier: true);

    final head = await customSelect(
      'SELECT COUNT(*) AS n, '
      // Cancelled invoices stay in the COUNT but carry no money: audit B RPT-007.
      "COALESCE(SUM(CASE WHEN LOWER(status) = 'cancelled' THEN 0 ELSE total END), 0) AS total, "
      "COALESCE(SUM(CASE WHEN LOWER(status) = 'cancelled' THEN 0 ELSE paid END), 0) AS paid "
      'FROM purchase_invoices WHERE $shownScope',
      variables: invVars,
      readsFrom: {purchaseInvoices},
    ).getSingle();

    // المرتجعاتُ بنفسِ صيغةِ [getPurchaseReturnedAmountsForInvoices] حرفاً
    // بحرف (‏`ABS(quantity) * unit_cost` بلا `COALESCE` على العامل) كي
    // يبقى مجموعُ البطاقة هو مجموعَ ما تطرحه الصفوفُ من «المتبقي».
    final (retScope, retVars) = scopeFor('pi.');
    final returns = await customSelect(
      'SELECT COALESCE(SUM(ABS(sm.quantity) * sm.unit_cost), 0) AS total '
      'FROM stock_movements sm '
      'JOIN purchase_invoices pi ON pi.id = sm.reference_id '
      "WHERE sm.reference_type = 'purchase_return' AND sm.deleted_at IS NULL AND $retScope${picked('pi.id')}",
      variables: retVars,
      readsFrom: {stockMovements, purchaseInvoices},
    ).getSingle();

    double num_(String k, Map<String, dynamic> d) =>
        (d[k] as num?)?.toDouble() ?? 0.0;
    int int_(String k, Map<String, dynamic> d) => (d[k] as num?)?.toInt() ?? 0;

    return PurchaseInvoiceSummary(
      invoiceCount: int_('n', head.data),
      totalAmount: num_('total', head.data),
      totalPaid: num_('paid', head.data),
      totalReturns: num_('total', returns.data),
      totalRemaining:
          await sumOpenRemaining(shownScope, invVars, supplier: true),
      paidCount: counts.paid,
      partialCount: counts.partial,
      unpaidCount: counts.unpaid,
    );
  }
}

// شرائحُ السداد («مدفوع/جزئي/غير مدفوع») في SQL لبطاقات قائمتي البيع والشراء
// وعدّاداتِهما، بقاعدة `invoiceSettlementStatus` نفسِها فوق
// [OpenInvoiceBalance.openInvoicesSql].

extension InvoiceSettlementBuckets on AppDatabase {
  /// `(invoice_id, bucket)` لكلّ فاتورة. والملغاةُ والمسودةُ خارجَ الشرائح.
  String _settlementBucketSql({required bool supplier}) => '''
    SELECT i.id AS invoice_id,
           CASE WHEN LOWER(COALESCE(i.status, '')) IN ('cancelled', 'voided', 'draft')
                  THEN 'none'
                WHEN COALESCE(o.open_remaining, 0) <= 0 THEN 'paid'
                WHEN i.paid > 0 THEN 'partial'
                ELSE 'unpaid' END AS bucket
    FROM ${supplier ? 'purchase_invoices' : 'sales_invoices'} i
    LEFT JOIN (${openInvoicesSql(supplier: supplier)}) o ON o.id = i.id''';

  /// شرطٌ يُبقي من [idColumn] فواتيرَ الشرائح [wanted] (غيرُ الفارغة).
  String settlementFilterSql(String idColumn, Set<String> wanted,
      {required bool supplier}) {
    final keys = const ['paid', 'partial', 'unpaid']
        .where(wanted.contains)
        .map((k) => "'$k'")
        .join(', ');
    return ' AND $idColumn IN (SELECT b.invoice_id '
        'FROM (${_settlementBucketSql(supplier: supplier)}) b '
        "WHERE b.bucket IN (${keys.isEmpty ? "''" : keys}))";
  }

  /// عدّادُ كلّ شريحةٍ على فواتير [scope].
  Future<({int paid, int partial, int unpaid})> countBySettlement(
    String scope,
    List<Variable> vars, {
    required bool supplier,
  }) async {
    final rows = await customSelect(
      'SELECT b.bucket, COUNT(*) AS n '
      'FROM (${_settlementBucketSql(supplier: supplier)}) b '
      'WHERE b.invoice_id IN (SELECT id FROM '
      '${supplier ? 'purchase_invoices' : 'sales_invoices'} WHERE $scope) '
      'GROUP BY b.bucket',
      variables: vars,
      readsFrom: openInvoicesReads(supplier: supplier),
    ).get();
    final n = {
      for (final r in rows)
        r.data['bucket'] as String: (r.data['n'] as num).toInt(),
    };
    return (
      paid: n['paid'] ?? 0,
      partial: n['partial'] ?? 0,
      unpaid: n['unpaid'] ?? 0,
    );
  }

  /// المرتجَعُ على فواتير البيع في [scope] بمصدرَيه — مجموعُ ما تطرحه صفوفُها
  /// ([getReturnedAmountsForInvoices])، لبطاقةٍ مرشَّحةٍ بشريحة.
  Future<double> salesReturnedOfInvoices(
      String scope, List<Variable> vars) async {
    final ids = 'SELECT id FROM sales_invoices WHERE $scope';
    final row = await customSelect(
      'SELECT COALESCE((SELECT SUM(${_formRefundNetSql()}) FROM safe_transactions '
      'WHERE reference_type IN $_formRefundTypesSql AND deleted_at IS NULL '
      'AND reference_id IN ($ids)), 0) '
      '+ COALESCE((SELECT SUM(l.doc_total) FROM ($_salesReturnDocLinkSql) l '
      'WHERE l.orig_id IN ($ids)), 0) AS total',
      variables: [...vars, ...vars],
      readsFrom: {safeTransactions, salesInvoices},
    ).getSingle();
    return asNumOrNull(row.data['total'])?.toDouble() ?? 0;
  }
}
