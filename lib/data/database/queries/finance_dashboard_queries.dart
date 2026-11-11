// استعلاماتُ «الأداء المالي» الجديدة — قراءةٌ فقط، محصورةٌ بنطاق الفروع.
//
// ⚠️ **لا تُنادَى إلا من `FinanceDashboardService`** بعد فحص الصلاحيّة
// (`dashboard_finance_view`) — فالفحصُ في طبقة الخدمة لا هنا، كي لا يجري أيُّ
// SQL ماليّ لمن لا يملكها. ولا يُستدعى أيٌّ منها من الواجهة مباشرة.
//
// ═══ اصطلاحُ النطاق (`scope`) ═══
//   • `null`   = بلا حصر (وصولٌ كامل).
//   • `{}`     = لا شيء (يفشل مغلقاً — لا استعلامَ أصلاً).
//   • `{ids}`  = الفروعُ المسموحة/المختارة.
// و[includeUnassigned] يُبقي صفوفَ «بلا فرع» (قديمةً) ظاهرةً عند نطاقٍ كاملٍ
// محصور (نفسُ قاعدة `getSalesByDateRange`)، ويُطفأ حين يختار المستخدمُ فرعاً
// بعينه كي لا تُنسَب إليه صفوفُ غيره.
//
// تُبنى بواجهة Drift المطبوعة لا بـSQL خام، فتعمل على SQLite وPostgreSQL
// بلا فروق.
import 'package:drift/drift.dart';

import '../../../domain/models/finance_dashboard_rows.dart';
import '../database.dart';

/// شرطُ الفرع على عمودٍ قابلٍ للـnull. راجع اصطلاحَ النطاق أعلاه.
Expression<bool> _inScope(
  GeneratedColumn<int> branchColumn,
  Set<int>? scope,
  bool includeUnassigned,
) {
  if (scope == null) return const Constant(true);
  if (scope.isEmpty) return const Constant(false);
  final inScope = branchColumn.isIn(scope);
  return includeUnassigned ? (inScope | branchColumn.isNull()) : inScope;
}

extension FinanceDashboardQueries on AppDatabase {
  /// آخرُ [limit] مستند مبيعاتٍ (بيعٌ ومرتجع) في [from]..[to].
  ///
  /// يستبعد المحذوفَ والملغى/المعدوم. الأعمدةُ المقروءةُ: الرقم · التاريخ ·
  /// النوع · المصدر · اسمُ العميل · اسمُ الفرع · الإجماليّ — لا هاتفَ ولا
  /// ملاحظاتٍ ولا مستخدمَ.
  Future<List<FinanceSalesDocRow>> financeRecentSalesDocuments({
    required DateTime from,
    required DateTime to,
    required Set<int>? scope,
    bool includeUnassigned = true,
    int limit = 10,
  }) async {
    if (scope != null && scope.isEmpty) return const [];
    final q = select(salesInvoices).join([
      leftOuterJoin(parties, parties.id.equalsExp(salesInvoices.customerId)),
      leftOuterJoin(branches, branches.id.equalsExp(salesInvoices.branchId)),
    ])
      ..where(
        salesInvoices.isDeleted.equals(false) &
            salesInvoices.invoiceDate.isBiggerOrEqualValue(from) &
            salesInvoices.invoiceDate.isSmallerOrEqualValue(to) &
            salesInvoices.status.isIn(const ['cancelled', 'voided']).not() &
            _inScope(salesInvoices.branchId, scope, includeUnassigned),
      )
      ..orderBy([
        OrderingTerm.desc(salesInvoices.invoiceDate),
        OrderingTerm.desc(salesInvoices.id),
      ])
      ..limit(limit);
    final rows = await q.get();
    return [
      for (final r in rows)
        () {
          final s = r.readTable(salesInvoices);
          return FinanceSalesDocRow(
            number: s.invoiceNumber,
            date: s.invoiceDate,
            isReturn: s.saleType == 'return',
            source: s.saleType,
            customer:
                r.readTableOrNull(parties)?.name ?? s.adhocCustomerName ?? '',
            branch: r.readTableOrNull(branches)?.name ?? '',
            amount: s.total,
          );
        }(),
    ];
  }

  /// آخرُ [limit] حركةٍ ماليّة: سنداتُ القبض/الصرف والتحويلاتُ من الخزينة،
  /// وقيودُ اليوميّة اليدويّة المرحَّلة — مدمجةً ومرتّبةً بالأحدث.
  ///
  /// • الخزينة: `safe_transactions` بلا محذوف، وبـ`reference_type` فارغٍ أو
  ///   سندِ قبض/صرف (فلا تدخل حركاتُ الفواتير ولا إغلاقُ الورديّات). والفرعُ
  ///   من `safes.branch_id`.
  /// • القيود: `journal_entries` المرحَّلة غيرُ التلقائيّة وغيرُ المرتبطة
  ///   بمستند (`reference_type` فارغ)، والمبلغُ = مجموعُ المدين.
  /// يُجلَب [limit] من كلّ مصدرٍ ثم يُدمجان ويُقتطع [limit]، فتكون النتيجةُ
  /// هي الأحدثَ فعلاً.
  Future<List<FinanceMovementRow>> financeRecentMovements({
    required DateTime from,
    required DateTime to,
    required Set<int>? scope,
    bool includeUnassigned = true,
    FinanceMovementKind? kind,
    int limit = 20,
  }) async {
    if (scope != null && scope.isEmpty) return const [];
    final out = <FinanceMovementRow>[];

    if (kind != FinanceMovementKind.journal) {
      final types = switch (kind) {
        FinanceMovementKind.receipt => const ['receipt'],
        FinanceMovementKind.payment => const ['payment'],
        FinanceMovementKind.transfer => const ['transfer'],
        _ => const ['receipt', 'payment', 'transfer'],
      };
      final q = select(safeTransactions).join([
        leftOuterJoin(safes, safes.id.equalsExp(safeTransactions.safeId)),
        leftOuterJoin(
            parties, parties.id.equalsExp(safeTransactions.partyId)),
        leftOuterJoin(branches, branches.id.equalsExp(safes.branchId)),
      ])
        ..where(
          safeTransactions.deletedAt.isNull() &
              safeTransactions.transactionType.isIn(types) &
              (safeTransactions.referenceType.isNull() |
                  safeTransactions.referenceType
                      .isIn(const ['receipt_voucher', 'payment_voucher'])) &
              safeTransactions.createdAt.isBiggerOrEqualValue(from) &
              safeTransactions.createdAt.isSmallerOrEqualValue(to) &
              _inScope(safes.branchId, scope, includeUnassigned),
        )
        ..orderBy([
          OrderingTerm.desc(safeTransactions.createdAt),
          OrderingTerm.desc(safeTransactions.id),
        ])
        ..limit(limit);
      for (final r in await q.get()) {
        final t = r.readTable(safeTransactions);
        final k = switch (t.transactionType) {
          'payment' => FinanceMovementKind.payment,
          'transfer' => FinanceMovementKind.transfer,
          _ => FinanceMovementKind.receipt,
        };
        out.add(FinanceMovementRow(
          kind: k,
          number: t.voucherNumber,
          date: t.createdAt,
          party: r.readTableOrNull(parties)?.name ?? '',
          branch: r.readTableOrNull(branches)?.name ?? '',
          amount: k == FinanceMovementKind.payment ? -t.amount : t.amount,
        ));
      }
    }

    if (kind == null || kind == FinanceMovementKind.journal) {
      final q = select(journalEntries).join([
        leftOuterJoin(branches, branches.id.equalsExp(journalEntries.branchId)),
      ])
        ..where(
          journalEntries.isDeleted.equals(false) &
              journalEntries.isPosted.equals(true) &
              journalEntries.isAutoPosted.equals(false) &
              journalEntries.referenceType.isNull() &
              journalEntries.entryDate.isBiggerOrEqualValue(from) &
              journalEntries.entryDate.isSmallerOrEqualValue(to) &
              _inScope(journalEntries.branchId, scope, includeUnassigned),
        )
        ..orderBy([
          OrderingTerm.desc(journalEntries.entryDate),
          OrderingTerm.desc(journalEntries.id),
        ])
        ..limit(limit);
      final entries = await q.get();
      final ids = [for (final r in entries) r.readTable(journalEntries).id];
      final totals = <int, double>{};
      if (ids.isNotEmpty) {
        final sumDebit = journalEntryLines.debit.sum();
        final sums = await (selectOnly(journalEntryLines)
              ..addColumns([journalEntryLines.entryId, sumDebit])
              ..where(journalEntryLines.entryId.isIn(ids))
              ..groupBy([journalEntryLines.entryId]))
            .get();
        for (final s in sums) {
          totals[s.read(journalEntryLines.entryId)!] = s.read(sumDebit) ?? 0;
        }
      }
      for (final r in entries) {
        final e = r.readTable(journalEntries);
        out.add(FinanceMovementRow(
          kind: FinanceMovementKind.journal,
          number: e.entryNumber,
          date: e.entryDate,
          party: '',
          branch: r.readTableOrNull(branches)?.name ?? '',
          amount: totals[e.id] ?? 0,
        ));
      }
    }

    out.sort((a, b) => b.date.compareTo(a.date));
    return out.length <= limit ? out : out.sublist(0, limit);
  }

  /// عددُ القيود غيرِ المرحَّلة المنتظرة للاعتماد ضمن النطاق.
  Future<int> financePendingApprovalCount({
    required Set<int>? scope,
    bool includeUnassigned = true,
  }) async {
    if (scope != null && scope.isEmpty) return 0;
    final count = journalEntries.id.count();
    final row = await (selectOnly(journalEntries)
          ..addColumns([count])
          ..where(
            journalEntries.isDeleted.equals(false) &
                journalEntries.isPosted.equals(false) &
                journalEntries.needsApproval.equals(true) &
                _inScope(journalEntries.branchId, scope, includeUnassigned),
          ))
        .getSingle();
    return row.read(count) ?? 0;
  }
}
