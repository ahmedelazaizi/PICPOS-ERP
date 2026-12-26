part of '../database.dart';

// ═══════════════════════════════════════════════════════════════════════════
// توزيعُ مبلغِ السند على الفواتير — `Payments` + `PaymentAllocations`
// ═══════════════════════════════════════════════════════════════════════════
//
// ═══ 🔴 سجلٌّ لا حركةُ مال ═══
//
// سندُ القبض/الصرف **قيَّد المالَ سلفاً**: `createReceiptVoucher` يحرّك
// الخزنةَ ويكتب قيدَ Dr Safe / Cr Customer ويحدّث `parties.balance`. وهذه
// الدالّةُ تسجّل **أين ذهب** ذلك المبلغ بين فواتيره — ولا تُنشئ قيداً ولا
// حركةَ خزنةٍ ولا تمسّ رصيدَ الطرف.
//
// ومَن يضيف هنا نداءً إلى `createReceiptVoucher` أو `createJournalEntry`
// يُنتج **ازدواجاً في المال**: الخزنةُ تزيد مرّتين والعميلُ يُقيَّد مرّتين،
// والقيدان متّزنان فلا فحصَ اتّزانٍ يمسك شيئاً.
//
// ═══ 🔴 ولا تُنادى في وضع العميل ═══
//
// المعرّفاتُ هنا `autoIncrement` محلّيّة، والاستراتيجيّتان تكتبان صفوفَ
// الخادم **بمعرّفاته** (`id: Value(parseInt(map['id']))`) عبر
// `insertOnConflictUpdate`. فصفٌّ محلّيٌّ برقمٍ يصادف رقمَ صفٍّ على الخادم
// يُستبدَل به صامتاً — ويذهب تخصيصُ المستخدم.
//
// فاختيارُ المستخدم يسافر مع السند بالمعرّف العامّ للفاتورة، ويناديها **المضيفُ**
// بمعرّفاته هو (`ClientVoucherAllocations`). ⇒ المنادي على الجهاز يمرّر
// `voucherRowId` الذي يعود من الكتابة **المحلّيّة**، وهو صفرٌ في وضع العميل —
// وعندها لا يُنادى.
//
// ═══ ⚠️ والثابتُ الذي تحفظه ═══
//
//     paid = paid_unallocated + Σ payment_allocations
//
// فهي ترفع `paid` بقدر التخصيص و**لا تمسّ** `paid_unallocated` — وذلك
// بالضبط ما يجعل إعادةَ الحساب في `PaymentAllocationSyncStrategy` تُرجع
// نفسَ الرقم بدل أن تمحو ما دُفع عند البيع.

/// فاتورةٌ مفتوحةٌ يجوز توزيعُ المبلغ عليها.
///
/// ⚠️ `total` هنا **صافي** المستحقّ على الفاتورة بعد المرتجع وفرق التقريب،
/// فيبقى `total - paid` هو «المتبقي المفتوح» عند كلّ قارئ.
typedef OpenInvoiceRow = ({
  String invoiceType,
  int id,
  String number,
  DateTime date,
  double total,
  double paid,
});

/// تخصيصُ مبلغٍ لفاتورةٍ بعينها.
typedef VoucherAllocationInput = ({
  /// `sales` أو `purchase` — مفرداتُ `PaymentAllocations.invoiceType`.
  String invoiceType,
  int invoiceId,
  double amount,
});

/// AR-1 — **التعريفُ الواحدُ لـ«المتبقي المفتوح» على فاتورة**:
///
///     max(0, total − paid − returned on account − rounding)
///
/// والمطروحُ من المرتجع ما نزل على حساب الطرف وحدَه (RET-1). وما رُدّ نقداً حرّك
/// الخزنةَ لا الذمّة: لو طُرح لنقص المفتوحُ عن الرصيد متى ارتدّ الشيكُ الذي سدّدها.
///
/// والمحذوفُ والملغى والمرتجَعُ كاملاً ومستندُ المرتجع نفسُه ليست ديناً. يقرؤه
/// توزيعُ السندات وسقفُ السداد وحالةُ الفاتورة بعده وتحريرُ نقاط الولاء وأعمارُ
/// الكشف وتقريرا التقادم وتفاصيلُ فاتورة الشراء؛ ونسخةٌ ثانيةٌ من الصيغة تُعيد
/// اختلافَ الأرقام بين الشاشات.
extension OpenInvoiceBalance on AppDatabase {
  /// استعلامٌ فرعيٌّ بلا متغيّرات: كلُّ أعمدة الفاتورة + `open_remaining`.
  ///
  /// المرتجعُ **شاملُ الضريبة** كما أنقص رصيدَ الطرف: صفوفُ تسوية الرصيد
  /// (`*_return_balance`) في `safe_transactions` ناقصاً صفوفَ عكسها، ومعها في
  /// البيع مستنداتُ المرتجع المرتبطة بالأصل ناقصاً ما دُفع منها. عكسُ مرتجع
  /// البيع الملغى يكتبه [recordCancelledSalesReturns].
  String openInvoicesSql({required bool supplier}) {
    final returns = supplier
        ? '''
          SELECT reference_id AS invoice_id,
                 SUM(CASE WHEN reference_type = 'purchase_return'
                          THEN amount ELSE -amount END) AS amount
          FROM safe_transactions
          WHERE reference_type IN ('purchase_return', 'purchase_return_reverse')
            AND category IN ('purchase_return_balance',
                             'purchase_return_balance_reverse')
            AND deleted_at IS NULL
          GROUP BY reference_id'''
        : '''
          SELECT invoice_id, SUM(amount) AS amount FROM (
            SELECT reference_id AS invoice_id,
                   CASE WHEN reference_type = 'sales_return'
                        THEN amount ELSE -amount END AS amount
            FROM safe_transactions
            WHERE reference_type IN ('sales_return', 'sales_return_reverse')
              AND category IN ('sales_return_balance',
                               'sales_return_balance_reverse')
              AND deleted_at IS NULL
            UNION ALL
            SELECT link.orig_id AS invoice_id, link.doc_on_account AS amount
            FROM ($_salesReturnDocLinkSql) link
          ) parts GROUP BY invoice_id''';
    final rounding =
        supplier ? '' : ' - COALESCE(i.rounding_adjustment, 0)';
    final raw = '(i.total - i.paid - COALESCE(r.amount, 0)$rounding)';
    final saleOnly = supplier
        ? ''
        : " AND (i.sale_type IS NULL OR i.sale_type != 'return')";
    // العتبةُ نصفُ وحدةٍ صغرى: غبارُ الفاصلة العائمة ليس ديناً.
    return '''
      SELECT i.*, CASE WHEN $raw > ${FinancialUtils.halfMinorUnit}
                       THEN $raw ELSE 0 END AS open_remaining
      FROM ${supplier ? 'purchase_invoices' : 'sales_invoices'} i
      LEFT JOIN ($returns) r ON r.invoice_id = i.id
      WHERE i.is_deleted = ${sqlBool(false)}
        AND i.status NOT IN ('returned', 'cancelled', 'voided')$saleOnly''';
  }

  /// الجداولُ التي يقرؤها [openInvoicesSql].
  Set<ResultSetImplementation> openInvoicesReads({required bool supplier}) =>
      {if (supplier) purchaseInvoices else salesInvoices, safeTransactions};

  /// المتبقي المفتوح على فاتورةٍ واحدة؛ صفرٌ للملغاة والمرتجعة والمحذوفة.
  Future<double> getInvoiceOpenRemaining(
    int invoiceId, {
    required bool supplier,
  }) async {
    final row = await customSelect(
      'SELECT o.open_remaining FROM (${openInvoicesSql(supplier: supplier)}) o '
      'WHERE o.id = ?',
      variables: [Variable<int>(invoiceId)],
      readsFrom: openInvoicesReads(supplier: supplier),
    ).getSingleOrNull();
    return FinancialUtils.round(
        asNumOrNull(row?.data['open_remaining'])?.toDouble() ?? 0);
  }

  /// [getInvoiceOpenRemaining] لعدّة فواتير — لصفوف القوائم والتقارير.
  Future<Map<int, double>> getOpenRemainingForInvoices(
    List<int> invoiceIds, {
    required bool supplier,
  }) async {
    final out = {for (final id in invoiceIds) id: 0.0};
    if (out.isEmpty) return out;
    final rows = await customSelect(
      'SELECT o.id, o.open_remaining '
      'FROM (${openInvoicesSql(supplier: supplier)}) o '
      'WHERE o.id IN (${List.filled(out.length, '?').join(',')})',
      variables: [for (final id in out.keys) Variable<int>(id)],
      readsFrom: openInvoicesReads(supplier: supplier),
    ).get();
    for (final r in rows) {
      out[r.data['id'] as int] = FinancialUtils.round(
          asNumOrNull(r.data['open_remaining'])?.toDouble() ?? 0);
    }
    return out;
  }

  /// مجموعُ المفتوح على فواتير [scope] (شرطٌ على أعمدتها) — لبطاقات المجاميع.
  Future<double> sumOpenRemaining(
    String scope,
    List<Variable> vars, {
    required bool supplier,
  }) async {
    final row = await customSelect(
      'SELECT COALESCE(SUM(open_remaining), 0) AS total '
      'FROM (${openInvoicesSql(supplier: supplier)}) o WHERE $scope',
      variables: vars,
      readsFrom: openInvoicesReads(supplier: supplier),
    ).getSingle();
    return FinancialUtils.round(
        asNumOrNull(row.data['total'])?.toDouble() ?? 0);
  }

  /// هل يتجاوز [amount] المتبقي المفتوح؟ السقفُ الواحدُ لكلّ مسارات السداد؛
  /// والمقارنةُ بالوحدات الصغرى.
  Future<bool> exceedsOpenRemaining(
    int invoiceId,
    double amount, {
    required bool supplier,
  }) async =>
      FinancialUtils.toMinorUnits(amount) >
      FinancialUtils.toMinorUnits(
          await getInvoiceOpenRemaining(invoiceId, supplier: supplier));

  /// القاعدةُ الواحدةُ لحالة الفاتورة بعد السداد — تُنادى **بعد** كتابة `paid`.
  ///
  /// ⚠️ حالةُ المرتجع والإلغاء تبقى: هي الأثرُ الذي تقرؤه شاشاتُ المرتجع
  /// والإلغاء، والسدادُ يُعرَض من المتبقي لا منها.
  Future<void> refreshInvoicePaymentStatus(
    int invoiceId, {
    required bool supplier,
  }) async {
    final table = supplier ? 'purchase_invoices' : 'sales_invoices';
    final row = await customSelect(
      'SELECT status, paid FROM $table '
      'WHERE id = ? AND is_deleted = ${sqlBool(false)}',
      variables: [Variable<int>(invoiceId)],
    ).getSingleOrNull();
    if (row == null ||
        const {'partial_return', 'returned', 'voided', 'cancelled'}
            .contains(row.data['status'])) {
      return;
    }
    final open = await getInvoiceOpenRemaining(invoiceId, supplier: supplier);
    final paid = asNumOrNull(row.data['paid'])?.toDouble() ?? 0;
    await customUpdate(
      'UPDATE $table SET status = ? WHERE id = ?',
      variables: [
        Variable<String>(
            open <= 0 ? 'paid' : (paid > 0 ? 'partial' : 'pending')),
        Variable<int>(invoiceId),
      ],
      updates: {if (supplier) purchaseInvoices else salesInvoices},
    );
  }

  /// يكتب لكلّ صفِّ مرتجعِ بيعٍ أُلغي على [invoiceId] صفّاً معاكساً، على نمط
  /// `purchase_return_reverse`. يعيد عددَ ما كُتب.
  ///
  /// الإلغاءُ لا يحذف صفوفَ المرتجع، والدليلُ عليه قيدُ `return_cancel`: معرّفُه
  /// مشتقٌّ من سند المرتجع بعينه، فمرتجعٌ لاحقٌ على الفاتورة نفسِها لا يُعكَس.
  /// والقيودُ الأقدمُ من ذلك المعرّف تُطابَق بالوقت: الإلغاءُ يشمل كلَّ ما سبقه.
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
    final byGid = {for (final e in entries) e.globalId: e};
    final cancels =
        entries.where((e) => e.referenceType == 'return_cancel').toList();
    if (cancels.isEmpty) return 0;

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

extension PaymentAllocationsDao on AppDatabase {
  /// يسجّل دفعةً واحدةً وتوزيعَها على فواتيرها.
  ///
  /// يُرجع معرّفَ صفِّ `Payments`.
  ///
  /// 🔴 **بلا حركةِ مالٍ ثانية** — راجع رأسَ الملفّ.
  Future<int> recordVoucherAllocations({
    required String paymentNumber,
    required DateTime paymentDate,
    required double amount,
    required String paymentMethod,
    required int safeId,

    /// `receipt` = سند قبض · `payment` = سند صرف.
    required String paymentType,
    required List<VoucherAllocationInput> allocations,
    int? partyId,
    int? userId,
    int? safeTransactionId,
    String? notes,
    String? globalId,
  }) async {
    if (allocations.isEmpty) {
      throw ArgumentError('لا فواتيرَ لتوزيع المبلغ عليها.');
    }
    for (final a in allocations) {
      if (a.amount <= 0) {
        throw ArgumentError(
          'مبلغُ التخصيص للفاتورة #${a.invoiceId} يجب أن يكون أكبر من صفر.',
        );
      }
      if (a.invoiceType != 'sales' && a.invoiceType != 'purchase') {
        throw ArgumentError('نوعُ فاتورةٍ غيرُ معروف: ${a.invoiceType}');
      }
    }

    // 🔴 **المجموعُ لا يتجاوز مبلغَ السند.** تخصيصٌ أكبرُ من المقبوض يُقفل
    //    فواتيرَ بمالٍ لم يُقبَض، ويخالف السندُ مجموعَ تخصيصاته فلا تعود
    //    المطابقةُ ممكنة. والمقارنةُ بالوحدات الصغرى لا بالكسر العائم.
    final allocatedMinor = allocations.fold<int>(
      0,
      (s, a) => s + FinancialUtils.toMinorUnits(a.amount),
    );
    if (allocatedMinor > FinancialUtils.toMinorUnits(amount)) {
      throw StateError(
        'مجموعُ التوزيع يتجاوز مبلغَ السند — وزّع ما لا يزيد عليه.',
      );
    }

    return transaction(() async {
      final paymentId = await into(payments).insert(
        PaymentsCompanion.insert(
          paymentNumber: paymentNumber,
          paymentDate: paymentDate,
          amount: amount,
          safeId: safeId,
          paymentType: paymentType,
          paymentMethod: Value(paymentMethod),
          partyId: Value(partyId),
          userId: Value(userId),
          safeTransactionId: Value(safeTransactionId),
          notes: Value(notes),
          globalId: Value(globalId ?? UuidV7.generate()),
        ),
      );

      for (final a in allocations) {
        await into(paymentAllocations).insert(
          PaymentAllocationsCompanion.insert(
            paymentId: paymentId,
            invoiceType: a.invoiceType,
            invoiceId: a.invoiceId,
            allocatedAmount: a.amount,
            globalId: Value(UuidV7.generate()),
          ),
        );
        await _advanceInvoicePaid(a);
      }
      for (final invoiceId in allocations
          .where((a) => a.invoiceType == 'sales')
          .map((a) => a.invoiceId)
          .toSet()) {
        await resignSalesInvoice(invoiceId);
      }
      for (final invoiceId in allocations
          .where((a) => a.invoiceType == 'purchase')
          .map((a) => a.invoiceId)
          .toSet()) {
        await resignPurchaseInvoice(invoiceId);
      }

      markTablesUpdated(
          {payments, paymentAllocations, salesInvoices, purchaseInvoices});
      return paymentId;
    });
  }

  /// الفواتيرُ المفتوحةُ لطرفٍ — ما بقي منه شيءٌ غيرُ مسدَّد
  /// ([OpenInvoiceBalance.openInvoicesSql]).
  ///
  /// ⚠️ **والمرتجعاتُ تُستثنى**: صفُّ المرتجع يعيش في `sales_invoices`
  /// بـ`sale_type = 'return'` (‏مواصفة ١١٣)، وإجماليُّه **سالبٌ بالمعنى**.
  /// فتخصيصُ قبضٍ عليه يعني «قبضتُ مالاً مقابلَ مرتجع» — وهو عكسُ ما وقع.
  Future<List<OpenInvoiceRow>> getOpenInvoicesForParty({
    required int partyId,
    required bool forSupplier,
  }) async {
    final rows = await customSelect(
      'SELECT o.id, o.invoice_number, o.invoice_date, o.paid, '
      'o.open_remaining '
      'FROM (${openInvoicesSql(supplier: forSupplier)}) o '
      'WHERE o.${forSupplier ? 'supplier_id' : 'customer_id'} = ? '
      'AND o.open_remaining > 0 '
      'ORDER BY o.invoice_date ASC',
      variables: [Variable<int>(partyId)],
      readsFrom: openInvoicesReads(supplier: forSupplier),
    ).get();

    return [
      for (final r in rows)
        (
          invoiceType: forSupplier ? 'purchase' : 'sales',
          id: r.data['id'] as int,
          number: r.data['invoice_number'] as String,
          date: DateTime.fromMillisecondsSinceEpoch(
              (r.data['invoice_date'] as int) * 1000),
          total: FinancialUtils.round((r.data['paid'] as num).toDouble() +
              (r.data['open_remaining'] as num).toDouble()),
          paid: (r.data['paid'] as num).toDouble(),
        ),
    ];
  }

  /// يرفع مسدَّدَ الفاتورة بقدر التخصيص — **وحدَه، بلا قاعدة**.
  ///
  /// ⚠️ **ولا يُنادى `updateSalesInvoicePaidAmount` — والسببُ الترتيبُ لا
  /// الحساب.** ذاك يُعيد حسابَ القاعدة `base = newPaid − Σ`، وهو يعطي هنا
  /// **نفسَ** النتيجة ما دام صفُّ التخصيص قد أُدرج قبله في الحلقة أعلاه.
  ///
  /// وقد جُرّب: طفرةُ استبداله **نجت** من السويّة كاملةً — لأنّ الصيغتَين
  /// متكافئتان بهذا الترتيب بالضبط. فلو عُكس السطران يوماً (إدراجٌ بعد
  /// الرفع) لصارت القاعدةُ `paid − 0` عند الأولى ثمّ `0` بالقصّ، ويعود
  /// المسدَّدُ إلى مجموع التخصيصات وحدَه عند أوّل إعادةِ حساب — أي **عينُ
  /// العطب** الذي بُني العمودُ لأجله.
  ///
  /// والكتابةُ المباشرةُ هنا لا تعتمد على ترتيبٍ إطلاقاً: ترفع `paid` بقدر
  /// التخصيص وتترك `paid_unallocated` كما هو.
  Future<void> _advanceInvoicePaid(VoucherAllocationInput a) async {
    final supplier = a.invoiceType == 'purchase';
    final open = await getInvoiceOpenRemaining(a.invoiceId, supplier: supplier);
    // 🔴 **ولا يتجاوز المتبقي المفتوح**: فاتورةٌ «مدفوعةٌ أكثرَ من قيمتها»
    //    تُنتج رصيداً دائناً في تقريرٍ وتُقرأ خطأَ إدخالٍ في آخر — والفائضُ
    //    سندُ دفعةٍ مقدَّمةٍ لا تخصيصُ فاتورة. والملغاةُ والمرتجعةُ متبقّيها صفر.
    final exceeds = open <= 0 ||
        FinancialUtils.toMinorUnits(a.amount) > FinancialUtils.toMinorUnits(open);
    if (!supplier) {
      final inv = await (select(salesInvoices)
            ..where((i) => i.id.equals(a.invoiceId)))
          .getSingleOrNull();
      if (inv == null) {
        throw StateError('لا فاتورةَ مبيعاتٍ بالرقم #${a.invoiceId}.');
      }
      final newPaid = inv.paid + a.amount;
      if (exceeds) {
        throw StateError(
          'التخصيصُ يتجاوز باقيَ الفاتورة ${inv.invoiceNumber} '
          '(الباقي ${open.toStringAsFixed(2)}).',
        );
      }
      await (update(salesInvoices)..where((i) => i.id.equals(a.invoiceId)))
          .write(SalesInvoicesCompanion(paid: Value(newPaid)));
      await refreshInvoicePaymentStatus(a.invoiceId, supplier: false);
      // الولاء 1-ب: سند قبضٍ يسدّد الفاتورةَ كاملةً يحرّر نقاطَها المعلّقة.
      await releasePendingLoyaltyIfSettled(a.invoiceId);
    } else {
      final inv = await (select(purchaseInvoices)
            ..where((i) => i.id.equals(a.invoiceId)))
          .getSingleOrNull();
      if (inv == null) {
        throw StateError('لا فاتورةَ مشترياتٍ بالرقم #${a.invoiceId}.');
      }
      final newPaid = inv.paid + a.amount;
      if (exceeds) {
        throw StateError(
          'التخصيصُ يتجاوز باقيَ فاتورة المشتريات #${inv.id} '
          '(الباقي ${open.toStringAsFixed(2)}).',
        );
      }
      await (update(purchaseInvoices)..where((i) => i.id.equals(a.invoiceId)))
          .write(PurchaseInvoicesCompanion(paid: Value(newPaid)));
      await refreshInvoicePaymentStatus(a.invoiceId, supplier: true);
    }
  }
}

/// معرّفُ دفعة التوزيع التي حملها شيكٌ بعينه: مشتقٌّ من معرّف ورقته، فارتدادُه
/// يعرف فواتيرَه بلا عمودٍ جديد.
String chequeAllocationGid(String paperGid) => 'chq-alloc-$paperGid';

/// PAY-1 — ارتدادُ الشيك يعيد رصيدَ الطرف، فيعود معه المتبقي على الفواتير التي
/// سدّدها؛ وإعادةُ إيداعه تسدّدها ثانيةً.
///
/// السندُ الأقدمُ من هذا الربط لا دفعةَ له بهذا المعرّف فلا يُمَسّ.
extension ChequeAllocationsDao on AppDatabase {
  Future<PaymentData?> _chequeAllocationPayment(String paperGid,
          {required bool reversed}) =>
      (select(payments)
            ..where((p) =>
                p.globalId.equals(chequeAllocationGid(paperGid)) &
                p.isDeleted.equals(reversed)))
          .getSingleOrNull();

  Future<List<PaymentAllocationData>> _allocationsOf(int paymentId) =>
      (select(paymentAllocations)
            ..where((a) => a.paymentId.equals(paymentId))
            ..orderBy([(a) => OrderingTerm.asc(a.id)]))
          .get();

  Future<void> _insertAllocation(int paymentId, VoucherAllocationInput a) =>
      into(paymentAllocations).insert(PaymentAllocationsCompanion.insert(
        paymentId: paymentId,
        invoiceType: a.invoiceType,
        invoiceId: a.invoiceId,
        allocatedAmount: a.amount,
        globalId: Value(UuidV7.generate()),
      ));

  Future<void> _resignInvoice(VoucherAllocationInput a) =>
      a.invoiceType == 'purchase'
          ? resignPurchaseInvoice(a.invoiceId)
          : resignSalesInvoice(a.invoiceId);

  Future<void> _setPaymentReversed(int paymentId, bool reversed) async {
    final now = DateTime.now();
    await (update(payments)..where((p) => p.id.equals(paymentId)))
        .write(PaymentsCompanion(
      isDeleted: Value(reversed),
      deletedAt: Value(reversed ? now : null),
      updatedAt: Value(now),
    ));
  }

  /// يعكس توزيعَ الشيك [paperGid] بصفوفٍ سالبة، فيبقى
  /// `paid = paid_unallocated + Σ payment_allocations` هنا وعند كلّ جهازٍ يسحب
  /// الصفوف. والتكرارُ لا يعكس مرّتين: الدفعةُ تُوسَم معكوسة.
  Future<void> reverseChequeAllocations(String paperGid) =>
      transaction(() async {
        final payment =
            await _chequeAllocationPayment(paperGid, reversed: false);
        if (payment == null) return;
        final net = <(String, int), double>{};
        for (final a in await _allocationsOf(payment.id)) {
          net.update((a.invoiceType, a.invoiceId), (v) => v + a.allocatedAmount,
              ifAbsent: () => a.allocatedAmount);
        }
        for (final MapEntry(key: (type, id), :value) in net.entries) {
          final amount = FinancialUtils.round(value);
          if (amount <= 0) continue;
          final row = (invoiceType: type, invoiceId: id, amount: -amount);
          await _insertAllocation(payment.id, row);
          await _lowerInvoicePaid(row);
          await _resignInvoice(row);
        }
        await _setPaymentReversed(payment.id, true);
      });

  /// يعيد توزيعَ شيكٍ أُعيد إيداعُه على فواتيره نفسِها، بقدر ما بقي مفتوحاً منها.
  Future<void> reapplyChequeAllocations(String paperGid) =>
      transaction(() async {
        final payment = await _chequeAllocationPayment(paperGid, reversed: true);
        if (payment == null) return;
        // آخرُ عكسٍ لكلّ فاتورة هو ما كان الشيكُ يسدّده منها.
        final reversedNow = <(String, int), double>{
          for (final a in await _allocationsOf(payment.id))
            if (a.allocatedAmount < 0)
              (a.invoiceType, a.invoiceId): -a.allocatedAmount,
        };
        for (final MapEntry(key: (type, id), :value) in reversedNow.entries) {
          final open =
              await getInvoiceOpenRemaining(id, supplier: type == 'purchase');
          final amount = value < open ? value : open;
          if (amount <= 0) continue;
          final row = (invoiceType: type, invoiceId: id, amount: amount);
          await _insertAllocation(payment.id, row);
          await _advanceInvoicePaid(row);
          await _resignInvoice(row);
        }
        await _setPaymentReversed(payment.id, false);
      });

  /// R-6 — فاتورةٌ تُلغى لا تمسك سنداً: ما خُصِّص لها يعود على الحساب بصفوفٍ
  /// سالبة. لا مالَ يتحرّك ولا قيد، فرصيدُ الطرف والأستاذُ لا يتغيّران.
  Future<void> releaseInvoiceAllocations(int invoiceId,
      {required bool supplier}) async {
    final type = supplier ? 'purchase' : 'sales';
    final rows = await (select(paymentAllocations)
          ..where((a) =>
              a.invoiceId.equals(invoiceId) &
              a.invoiceType.equals(type) &
              a.deletedAt.isNull()))
        .get();
    final net = <int, double>{};
    for (final a in rows) {
      net.update(a.paymentId, (v) => v + a.allocatedAmount,
          ifAbsent: () => a.allocatedAmount);
    }
    for (final MapEntry(key: paymentId, :value) in net.entries) {
      final amount = FinancialUtils.round(value);
      if (amount <= 0) continue;
      final row = (invoiceType: type, invoiceId: invoiceId, amount: -amount);
      await _insertAllocation(paymentId, row);
      await _lowerInvoicePaid(row);
      await _resignInvoice(row);
    }
  }

  /// [a] بمبلغٍ سالب: يُنقص مسدَّدَ الفاتورة ولا ينزل به تحت الصفر.
  Future<void> _lowerInvoicePaid(VoucherAllocationInput a) async {
    final supplier = a.invoiceType == 'purchase';
    double lowered(double paid) {
      final next = FinancialUtils.round(paid + a.amount);
      return next < 0 ? 0 : next;
    }

    if (supplier) {
      final query = select(purchaseInvoices)
        ..where((i) => i.id.equals(a.invoiceId));
      final inv = await query.getSingleOrNull();
      if (inv == null) return;
      await (update(purchaseInvoices)..where((i) => i.id.equals(a.invoiceId)))
          .write(PurchaseInvoicesCompanion(paid: Value(lowered(inv.paid))));
    } else {
      final query = select(salesInvoices)
        ..where((i) => i.id.equals(a.invoiceId));
      final inv = await query.getSingleOrNull();
      if (inv == null) return;
      await (update(salesInvoices)..where((i) => i.id.equals(a.invoiceId)))
          .write(SalesInvoicesCompanion(paid: Value(lowered(inv.paid))));
    }
    await refreshInvoicePaymentStatus(a.invoiceId, supplier: supplier);
  }
}
