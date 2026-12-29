part of '../database.dart';

/// مفتاحُ كميّات الأسطر في `old_value` سجلّ مرتجع الشاشة.
const String kReturnedLinesKey = 'returnedLines';

extension SalesReturnCapDao on AppDatabase {
  /// الكميةُ المرتجعة الصافية لكل صنف على فاتورة بيع [originalInvoiceId]،
  /// بوحدة الأساس — **المصدرُ الوحيد** لكل حدود الكمية (المكتب والمسودات
  /// والواجهة وحدّ الخادم). تجمع الشكلين المحفوظين معاً، وهما متنافيان لكل
  /// مرتجع فلا عدّ مزدوج:
  ///
  ///  1. **مستندُ مرتجع** (`sale_type='return'` غير محذوف) — مرتجعُ الهاتف/
  ///     الـAPI والمرتجعُ السريع. يُحسب من **بنوده** لا من حركات مخزونه (أصنافُ
  ///     الوصفات قد لا تكتب حركة). والرابطُ بالأصل: المعرّفُ العالميّ في
  ///     `notes` حاسمٌ متى وُجد على الطرفين؛ وإلا العمودُ `original_invoice_id`؛
  ///     وإلا الرقمُ في `notes` (للصفوف الأقدم التي لم يُعبَّأ عمودُها).
  ///  2. **حركاتُ `sales_return`** بمرجع الأصل (مرتجعُ الاستمارة والمسودات
  ///     والاستبدال: لا يُنشئ مستنداً) ناقصاً حركاتِ `return_cancel` بمرجعه،
  ///     ومعها ما لا حركةَ له من سجلّها ([returnedWithoutMovement]).
  Future<Map<int, double>> getReturnedBaseQtyByProduct(
    int originalInvoiceId,
  ) async {
    final out = <int, double>{};
    final original = await getSalesInvoiceById(originalInvoiceId);
    final gid = original?.globalId;
    final hasGid = gid != null && gid.isNotEmpty;

    final docs = await (select(salesInvoices)
          ..where((s) =>
              s.saleType.equals('return') &
              s.isDeleted.equals(false) &
              (s.originalInvoiceId.equals(originalInvoiceId) |
                  (s.notes.like('Return for invoice #%') &
                      (s.notes.like('%#$originalInvoiceId%') |
                          (hasGid
                              ? s.notes.like('%|gid:$gid%')
                              : const Constant(false)))))))
        .get();
    final linked = <int>[
      for (final r in docs)
        if (_returnDocLinksTo(r, originalInvoiceId, hasGid ? gid : null)) r.id,
    ];
    if (linked.isNotEmpty) {
      final items = await (select(salesInvoiceItems)
            ..where((i) => i.invoiceId.isIn(linked) & i.deletedAt.isNull()))
          .get();
      for (final i in items) {
        final factor = i.quantityInBase > 0 ? i.quantityInBase : 1.0;
        out[i.productId] = (out[i.productId] ?? 0) + i.quantity * factor;
      }
    }

    for (final e in (await getStandaloneReturnedNetByProduct(originalInvoiceId))
        .entries) {
      out[e.key] = (out[e.key] ?? 0) + e.value;
    }
    out.removeWhere((_, qty) => qty <= 0);
    return out;
  }

  /// الشكلُ الثاني وحدَه (حركاتُ `sales_return` ناقصاً `return_cancel`)، **صافياً
  /// كما هو** (قد يكون سالباً لصنفٍ أُلغي مرتجعُه)؛ [getReturnedBaseQtyByProduct]
  /// يضمّه إلى مستندات المرتجع، وحدُّ القيمة يحتاجه منفصلاً لأنّ لهذا الشكل
  /// قيمةً لا يحملها مستند.
  Future<Map<int, double>> getStandaloneReturnedNetByProduct(
    int originalInvoiceId,
  ) async {
    final rows = await customSelect(
      'SELECT product_id, COALESCE(SUM(CASE WHEN movement_type = \'return\' '
      'THEN ABS(quantity) ELSE -ABS(quantity) END), 0) AS net '
      'FROM stock_movements WHERE reference_id = ? AND deleted_at IS NULL AND '
      // ب4: حركاتُ الإضافات المرتبطة ليست كمياتِ أصنافٍ مرتجَعة.
      'source_line_global_id IS NULL AND '
      "((reference_type = 'sales_return' AND movement_type = 'return') OR "
      "(reference_type = 'return_cancel' AND movement_type = 'return_cancel')) "
      'GROUP BY product_id',
      variables: [Variable<int>(originalInvoiceId)],
      readsFrom: {stockMovements},
    ).get();
    final net = {
      for (final row in rows)
        row.data['product_id'] as int: (row.data['net'] as num).toDouble(),
    };
    final original = await getSalesInvoiceById(originalInvoiceId);
    if (original == null) return net;
    final unmoved = await returnedWithoutMovement(original);
    if (unmoved.isEmpty) return net;
    for (final line in await getSalesInvoiceItems(originalInvoiceId)) {
      final quantity = unmoved[returnLineKey(line)];
      if (quantity == null) continue;
      final factor = line.quantityInBase > 0 ? line.quantityInBase : 1.0;
      net[line.productId] = (net[line.productId] ?? 0) + quantity * factor;
    }
    return net;
  }

  /// هويّةُ سطر بيعٍ في سجلّ مرتجعه: معرّفُه العامّ، فهو نفسُه على كلّ قاعدة.
  String returnLineKey(SalesInvoiceItem line) => line.globalId ?? '#${line.id}';

  /// ما أرجعته شاشةُ المرتجعات من [original] ولم يكتب حركةَ مخزون (وصفةٌ أو صنفٌ
  /// لا يتتبّع مخزوناً) وما زال حيّاً: {هويّةُ السطر: كميتُه بوحدة بيعه}.
  ///
  /// تكتبه الشاشةُ في `old_value` سجلِّ `refund` مع سنده. ومرتجعٌ أقدمُ من ذلك
  /// بلا كميّة: يحدّه حدُّ القيمة وحدَه.
  Future<Map<String, double>> returnedWithoutMovement(
    SalesInvoiceData original,
  ) async {
    final logs = await (select(activityLogs)
          ..where((l) =>
              l.entityType.equals('invoice') &
              l.entityId.equals(original.id) &
              l.action.equals('refund') &
              l.oldValue.isNotNull() &
              l.newValue.isNotNull()))
        .get();
    if (logs.isEmpty) return const {};
    final undone = await undoneReturnVouchers(
        original, {for (final l in logs) l.newValue!});
    final out = <String, double>{};
    for (final l in logs) {
      if (undone.contains(l.newValue)) continue;
      final Object? json = jsonDecode(l.oldValue!);
      final lines = json is Map ? json[kReturnedLinesKey] : null;
      if (lines is! Map) continue;
      for (final MapEntry(:key, :value) in lines.entries) {
        if (value is! num) continue;
        out.update('$key', (v) => v + value,
            ifAbsent: () => value.toDouble());
      }
    }
    return out;
  }

  /// سنداتُ [vouchers] التي أُلغيت أو عُكست: لقيد كلٍّ منها قيدٌ `-rev`.
  Future<Set<String>> undoneReturnVouchers(
    SalesInvoiceData original,
    Set<String> vouchers,
  ) async {
    final reversal = {
      for (final v in vouchers)
        '${JournalEntryGid.compute(
          sourceType: JournalEntryGid.sourceSalesReturn,
          sourceGid: _salesReturnSourceGid(original, v),
          verb: 'post',
        )}-rev': v,
    };
    final found = await (select(journalEntries)
          ..where((e) =>
              e.globalId.isIn(reversal.keys) & e.isDeleted.equals(false)))
        .get();
    return {for (final e in found) reversal[e.globalId]!};
  }

  bool _returnDocLinksTo(SalesInvoiceData doc, int originalId, String? gid) {
    final noteGid = returnOriginalGidFromNote(doc.notes);
    if (noteGid != null && gid != null) return noteGid == gid;
    final column = doc.originalInvoiceId;
    if (column != null) return column == originalId;
    return returnOriginalIdFromNote(doc.notes) == originalId;
  }

  /// Returns the net returned quantity (base units) of one product.
  ///
  /// Prefer [getReturnedQuantitiesForInvoice] when loading every product.
  Future<double> getReturnedQuantityForInvoiceItem({
    required int invoiceId,
    required int productId,
  }) async =>
      (await getReturnedBaseQtyByProduct(invoiceId))[productId] ?? 0.0;

  /// Returns net base-unit quantities by product in one pass.
  Future<Map<int, double>> getReturnedQuantitiesForInvoice(int invoiceId) =>
      getReturnedBaseQtyByProduct(invoiceId);
}

// ── إلغاءُ مرتجع بيع: ما كتبه ولم يُلغَ بعد، وأثرُ إلغائه في الكشوف والتقارير ──

/// ما كتبه مرتجعٌ ولم يأخذه إلغاءٌ ولا «عكس» بعد: وحدَه ما يُعكَس.
///
/// مرتجعاتُ شاشة المرتجعات تُكتب كلُّها بمرجع الفاتورة الأصل، فبعد «مرتجع ثم
/// إلغاء ثم مرتجع» تبقى صفوفُ الأول بجانب صفوف الثاني.
class LiveSalesReturn {
  const LiveSalesReturn({
    required this.movements,
    required this.refunds,
    required this.entries,
  });

  /// حركاتُ `return` التي أعادت بضاعةً إلى الرفّ، وما أعاد خاماتِ الوصفات.
  final List<StockMovement> movements;

  /// ما خرج من الخزائن رداً.
  final List<SafeTransactionData> refunds;

  /// قيودُ المرتجع (بلا قيد الإتلاف).
  final List<JournalEntryData> entries;

  bool get isEmpty => movements.isEmpty && refunds.isEmpty && entries.isEmpty;
}

extension SalesReturnCancelDao on AppDatabase {
  /// الفاتورةُ كما هي الآن في القاعدة، وصفُّها مقفولٌ على PostgreSQL حتى نهاية
  /// المعاملة: الشاشةُ قد تحمل حالةً قديمة، وإلغاءان متزامنان يعكسان مرتين.
  Future<SalesInvoiceData?> lockInvoiceForReturnCancel(int invoiceId) async {
    if (isPostgres) {
      await customSelect('SELECT id FROM sales_invoices WHERE id = ? FOR UPDATE',
          variables: [Variable<int>(invoiceId)]).get();
    }
    return getSalesInvoiceById(invoiceId);
  }

  /// [event]: مستندُ مرتجعٍ، أو الفاتورةُ الأصلُ لمرتجعات شاشة المرتجعات.
  Future<LiveSalesReturn> liveSalesReturn(SalesInvoiceData event) async {
    final posted = await (select(journalEntries)
          ..where((e) =>
              e.referenceType.equals('sales_return') &
              e.referenceId.equals(event.id) &
              e.isDeleted.equals(false)))
        .get();
    String reversalOf(JournalEntryData e) => (e.globalId ?? '').isEmpty
        ? 'return-cancel-${e.id}-rev'
        : '${e.globalId}-rev';
    final reversals = {
      for (final e in await (select(journalEntries)
            ..where((e) => e.globalId.isIn(posted.map(reversalOf))))
          .get())
        e.globalId,
    };
    final entries = [
      for (final e in posted)
        if (!reversals.contains(reversalOf(e))) e,
    ];

    // نقدُ المستند يكتبه مسارُ البيع: `sales_invoice` بفئة `return`.
    final isDocument = event.saleType == 'return';
    final cash = await (select(safeTransactions)
          ..where((t) =>
              t.referenceId.equals(event.id) &
              t.deletedAt.isNull() &
              ((t.referenceType.equals('sales_return') &
                      t.category.equals('sales_return')) |
                  (Constant(isDocument) &
                      t.referenceType.equals('sales_invoice') &
                      t.category.equals('return')) |
                  (t.referenceType.equals('return_cancel') &
                      t.category.equals('return_cancel')))))
        .get();
    final lastGivenBack = cash
        .where((t) => t.referenceType == 'return_cancel')
        .fold<int>(0, (last, t) => t.id > last ? t.id : last);
    final entryOf = {for (final e in posted) e.globalId: e};
    bool isLive(SafeTransactionData t) {
      // السندُ يقول قيدَه بعينه؛ وما لا قيدَ له بسنده يشمله كلُّ إلغاءٍ بعده.
      final entry = entryOf[JournalEntryGid.compute(
        sourceType: JournalEntryGid.sourceSalesReturn,
        sourceGid: _salesReturnSourceGid(event, t.voucherNumber),
        verb: 'post',
      )];
      return entry == null ? t.id > lastGivenBack : entries.contains(entry);
    }

    return LiveSalesReturn(
      movements: await _liveReturnMovements(
        event.id,
        (m) =>
            (m.referenceType.isIn(const ['sales_return', 'sales_invoice']) &
                m.movementType.equals('return')) |
            (m.referenceType.equals('sales_return') &
                m.movementType.equals(stockMovementSaleAutoDepleteReturn)),
        undoneAs: const ['return_cancel', stockMovementSaleAutoDeplete],
      ),
      refunds: [
        for (final t in cash)
          if (t.referenceType != 'return_cancel' && isLive(t)) t,
      ],
      entries: entries,
    );
  }

  /// هدرُ المرتجع التالف الذي لم يُؤخذ بعد.
  Future<List<StockMovement>> liveReturnWaste(int returnId) =>
      _liveReturnMovements(
        returnId,
        (m) => m.referenceType.equals('sales_return_damaged'),
        undoneAs: const ['waste'],
      );

  /// الحركةُ المأخوذة تشير إليها حركةُ إلغائها بمعرّفها. والإلغاءاتُ الأقدم بلا
  /// هذه الإشارة أخذت كلَّ ما سبقها على المرجع نفسه.
  Future<List<StockMovement>> _liveReturnMovements(
    int returnId,
    Expression<bool> Function($StockMovementsTable) written, {
    required List<String> undoneAs,
  }) async {
    Future<List<StockMovement>> read(
            Expression<bool> Function($StockMovementsTable) which) =>
        (select(stockMovements)
              ..where((m) =>
                  m.referenceId.equals(returnId) &
                  m.deletedAt.isNull() &
                  which(m))
              ..orderBy([(m) => OrderingTerm.asc(m.id)]))
            .get();
    final undone = await read((m) =>
        m.referenceType.equals('return_cancel') &
        m.movementType.isIn(undoneAs));
    final taken = {for (final m in undone) m.reversesMovementGlobalId};
    final lastUnlinked = undone
        .where((m) => m.reversesMovementGlobalId == null)
        .fold<int>(0, (last, m) => m.id > last ? m.id : last);
    return [
      for (final m in await read(written))
        if (m.id > lastUnlinked &&
            (m.globalId == null || !taken.contains(m.globalId)))
          m,
    ];
  }

  /// يكتب لكلّ صفِّ مرتجعِ بيعٍ أُلغي أو عُكس على [invoiceId] صفّاً معاكساً، على
  /// نمط `purchase_return_reverse`. يعيد عددَ ما كُتب.
  ///
  /// الإلغاءُ لا يحذف صفوفَ المرتجع، والدليلُ عليه قيدُ `return_cancel` أو
  /// `reversal` (زرّ «عكس»): معرّفُه مشتقٌّ من سند المرتجع بعينه، فمرتجعٌ لاحقٌ
  /// على الفاتورة نفسِها لا يُعكَس. والقيودُ الأقدمُ من ذلك المعرّف تُطابَق
  /// بالوقت: الإلغاءُ يشمل كلَّ ما سبقه.
  ///
  /// لا يحرّك مالاً (`memo`)، ومعرّفُ الصفّ حتميٌّ فالإعادةُ لا تكرّره.
  Future<int> recordCancelledSalesReturns(int invoiceId) async {
    final invoice = await (select(salesInvoices)
          ..where((i) => i.id.equals(invoiceId)))
        .getSingleOrNull();
    if (invoice == null) return 0;
    final entries = await (select(journalEntries)
          ..where((e) =>
              e.referenceType.isIn(const ['sales_return', 'return_cancel']) &
              e.referenceId.equals(invoiceId) &
              e.isDeleted.equals(false))
          ..orderBy([(e) => OrderingTerm.asc(e.id)]))
        .get();
    final mirrors = await (select(journalEntries)
          ..where((e) =>
              e.referenceType.equals('reversal') &
              e.referenceId.isIn([
                for (final e in entries)
                  if (e.referenceType == 'sales_return') e.id,
              ]) &
              e.isDeleted.equals(false)))
        .get();
    final byGid = {for (final e in [...entries, ...mirrors]) e.globalId: e};
    final cancels =
        entries.where((e) => e.referenceType == 'return_cancel').toList();
    if (cancels.isEmpty && mirrors.isEmpty) return 0;

    final rows = await (select(safeTransactions)
          ..where((t) =>
              t.referenceType
                  .isIn(const ['sales_return', 'sales_return_reverse']) &
              t.referenceId.equals(invoiceId) &
              t.deletedAt.isNull()))
        .get();
    final written = {for (final t in rows) t.globalId};
    var count = 0;
    for (final t in rows.where((t) => t.referenceType == 'sales_return')) {
      final gid =
          'sret-rev-${invoice.globalId ?? 'invid$invoiceId'}-${t.id}';
      if (written.contains(gid)) continue;
      final posted = JournalEntryGid.compute(
        sourceType: JournalEntryGid.sourceSalesReturn,
        sourceGid: _salesReturnSourceGid(invoice, t.voucherNumber),
        verb: 'post',
      );
      final cancel = byGid.containsKey(posted)
          ? byGid['$posted-rev']
          : cancels
              .where((e) => !e.createdAt.isBefore(t.createdAt))
              .firstOrNull;
      if (cancel == null) continue;
      await into(safeTransactions).insert(SafeTransactionsCompanion.insert(
        voucherNumber: 'CAN-${t.voucherNumber}',
        safeId: t.safeId,
        transactionType: 'memo',
        category: '${t.category}_reverse',
        amount: t.amount,
        balanceAfter: (await getSafeById(t.safeId))?.balance ?? 0,
        referenceType: const Value('sales_return_reverse'),
        referenceId: Value(invoiceId),
        partyId: Value(t.partyId ?? invoice.customerId),
        description: Value('إلغاء مرتجع فاتورة ${invoice.invoiceNumber}'),
        userId: Value(t.userId),
        createdAt: Value(cancel.createdAt),
        globalId: Value(gid),
      ));
      count++;
    }
    return count;
  }

  /// يعالج الإلغاءاتِ التي سجّلتها نسخٌ أقدم قبل [recordCancelledSalesReturns].
  /// يعمل عند كلّ إقلاعٍ للمضيف والمستقلّ، والتشغيلُ الثاني لا يكتب شيئاً.
  Future<int> backfillCancelledSalesReturns() => transaction(() async {
        final ids = await customSelect(
          'SELECT DISTINCT t.reference_id AS id FROM safe_transactions t '
          "JOIN journal_entries e ON e.reference_type = 'return_cancel' "
          'AND e.reference_id = t.reference_id '
          "WHERE t.reference_type = 'sales_return' AND t.deleted_at IS NULL",
        ).get();
        var count = 0;
        for (final r in ids) {
          count += await recordCancelledSalesReturns(
              (r.data['id'] as num).toInt());
        }
        return count;
      });
}

// ── ما تقرؤه التقارير ────────────────────────────────────────────────────────

/// صفوفُ خزنة مرتجع الشاشة وصفوفُ إلغائها، وصافيها: الإلغاءُ يُطرح بتاريخه.
const String _formRefundTypesSql = "('sales_return', 'sales_return_reverse')";
String _formRefundNetSql([String p = '']) =>
    "CASE WHEN ${p}reference_type = 'sales_return' "
    'THEN ${p}amount ELSE -${p}amount END';

/// مستنداتُ المرتجع أحداثاً: المستندُ بتاريخه (`event_sign = 1`)، والملغى مرةً
/// ثانيةً سالباً بتاريخ إلغائه، فتبقى فترةُ المرتجع كما كانت.
const String _returnDocEventsSql = '''
SELECT r.*, 1 AS event_sign, r.invoice_date AS event_at FROM sales_invoices r
WHERE r.sale_type = 'return' AND ((r.is_deleted = 0
        AND r.status NOT IN ('cancelled', 'voided'))
    OR (r.status = 'voided' AND r.deleted_at IS NOT NULL))
UNION ALL
SELECT r.*, -1, r.deleted_at FROM sales_invoices r
WHERE r.sale_type = 'return' AND r.status = 'voided'
  AND r.deleted_at IS NOT NULL''';

/// قيودُ المرتجعات وقيودُ إلغائها وعكسها: `(id, entry_date, kind, invoice_id)`.
/// قيدُ الإلغاء يأخذ نوعَ القيد الذي عكسه ومرجعَه، فمجموعُهما صفر.
const String _returnEntriesSql = '''
SELECT je.id, je.entry_date, je.is_posted, je.is_deleted,
       COALESCE(o.reference_type, CASE je.reference_type
         WHEN 'return_cancel' THEN 'sales_return'
         ELSE je.reference_type END) AS kind,
       COALESCE(o.reference_id, je.reference_id) AS invoice_id
FROM journal_entries je
LEFT JOIN journal_entries o
  ON o.reference_type IN ('sales_return', 'sales_return_damaged')
 AND o.id = CASE je.reference_type
       WHEN 'reversal' THEN je.reference_id
       WHEN 'return_cancel' THEN (SELECT x.id FROM journal_entries x
         WHERE x.global_id = SUBSTR(je.global_id, 1, LENGTH(je.global_id) - 4))
     END
WHERE je.reference_type IN
        ('sales_return', 'sales_return_damaged', 'return_cancel', 'reversal')
  AND (je.reference_type <> 'reversal' OR o.id IS NOT NULL)''';
