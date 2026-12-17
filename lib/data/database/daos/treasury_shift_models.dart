part of '../database.dart';

/// One expense line item surfaced by [getShiftClosingAggregates] for the
/// dialog's "detailed expenses" drop-down.
class ShiftClosingExpenseItem {
  final String description;
  final double amount;
  final String safeType; // 'cash' | 'bank' | 'click'
  const ShiftClosingExpenseItem({
    required this.description,
    required this.amount,
    required this.safeType,
  });
}

/// Per-channel aggregation of everything that touched the cashier's drawer
/// during a shift. Produced by [getShiftClosingAggregates] and consumed by
/// the shift-close reconciliation dialog so the accountant can match each
/// channel (cash drawer / bank POS tape / e-wallet / AR) against what the
/// system recorded.
///
/// Channels used everywhere:
///   - `cash`   — physical money in the cash drawer.
///   - `bank`   — any card / transfer / POS-machine channel.
///   - `click`  — mobile-wallet (Click Pay) channel.
///   - `credit` — not a drawer; tracks AR movement only (no "actual" count).
///
/// Every `cash/bank/click` field corresponds to a matching
/// `sales_invoices.payment_method` bucket or a `safes.safe_type` bucket for
/// vouchers. `credit` applies to invoices only — a voucher is always paid
/// through a physical safe, not an AR ledger.
class ShiftClosingAggregates {
  // ── Sales (customer-paid us) ──────────────────────────────────────────
  final double salesCash;
  final double salesBank;
  final double salesClick;
  final double salesCredit; // sum of `total` for paymentMethod=='credit'
  final int salesCreditCount; // number of credit/partial-credit sales
  final int salesCount; // non-return invoices
  final int counterSalesCount;
  final int tableSalesCount;
  final double counterSalesTotal;
  final double tableSalesTotal;

  // ── Returns (we paid back customer) ───────────────────────────────────
  final double returnsCash;
  final double returnsBank;
  final double returnsClick;
  final double returnsCredit; // AR-only refunds (paymentMethod=='credit')
  final int returnsCount;

  // ── Receipt vouchers (money IN, non-sales) ────────────────────────────
  // Typical cause: a customer paying off an older credit invoice.
  final double receiptCash;
  final double receiptBank;
  final double receiptClick;
  final int receiptCount;

  // ── Payment vouchers (money OUT to suppliers / other) ─────────────────
  // Excludes expenses (tracked separately) — these are `payment` rows with
  // non-expense categories (e.g. supplier settlements).
  final double paymentCash;
  final double paymentBank;
  final double paymentClick;
  final int paymentCount;

  // ── Expenses (money OUT for salaries / rent / utilities / etc.) ───────
  final double expensesCash;
  final double expensesBank;
  final double expensesClick;
  final int expensesCount;
  final List<ShiftClosingExpenseItem> expensesList;

  // ── Opening balance + shift metadata ──────────────────────────────────
  final double openingBalance; // cash only — bank/click start at 0 each shift
  final DateTime? shiftStartTime;

  /// DEFECT-027 — the DRAWER-level expected cash (what the stored settlement will
  /// use: everyone who touched the drawer, via [computeShiftDrawerScope]). Set only
  /// when the aggregate is computed for a concrete shift (shiftId); null keeps the
  /// legacy per-user figure for callers without a shift.
  final double? drawerExpectedCash;

  // ── سطران مستقلّان (و-2) — **خارج** المبيعات والمردودات ──────────────────
  /// «تصحيح طريقة دفع»: عددُ الفواتير التي صُحِّح دفعُها في النافذة، ومجموعُ
  /// المبالغ المنقولة. نقلٌ بين وسائل القبض لا إيرادٌ ولا مردود.
  final int paymentCorrectionCount;
  final double paymentCorrectionAmount;

  /// «مردود تصحيحي في الوردية نفسها»: مردودٌ مرتبطٌ (original_invoice_id)
  /// بفاتورةٍ صدرت في النافذة نفسها — عددُه وقيمتُه.
  final int sameShiftCorrectiveReturnCount;
  final double sameShiftCorrectiveReturnValue;

  /// «عكس مصروف» (S-EXP · ق-4): مستندُ العكس (receipt فئة expense_reversal)
  /// بندٌ مستقلٌّ **لا** يدخل «سندات القبض». المبلغُ يعود إلى الدرج فيُحسب في
  /// النقد المتوقّع (ضمن نطاق درج الوردية)، والأصلُ يبقى في وردية إنشائه.
  final int expenseReversalCount;
  final double expenseReversalCash;
  final double expenseReversalBank;
  final double expenseReversalClick;

  const ShiftClosingAggregates({
    this.salesCash = 0,
    this.salesBank = 0,
    this.salesClick = 0,
    this.salesCredit = 0,
    this.salesCreditCount = 0,
    this.salesCount = 0,
    this.counterSalesCount = 0,
    this.tableSalesCount = 0,
    this.counterSalesTotal = 0,
    this.tableSalesTotal = 0,
    this.returnsCash = 0,
    this.returnsBank = 0,
    this.returnsClick = 0,
    this.returnsCredit = 0,
    this.returnsCount = 0,
    this.receiptCash = 0,
    this.receiptBank = 0,
    this.receiptClick = 0,
    this.receiptCount = 0,
    this.paymentCash = 0,
    this.paymentBank = 0,
    this.paymentClick = 0,
    this.paymentCount = 0,
    this.expensesCash = 0,
    this.expensesBank = 0,
    this.expensesClick = 0,
    this.expensesCount = 0,
    this.expensesList = const [],
    this.openingBalance = 0,
    this.shiftStartTime,
    this.drawerExpectedCash,
    this.paymentCorrectionCount = 0,
    this.paymentCorrectionAmount = 0,
    this.sameShiftCorrectiveReturnCount = 0,
    this.sameShiftCorrectiveReturnValue = 0,
    this.expenseReversalCount = 0,
    this.expenseReversalCash = 0,
    this.expenseReversalBank = 0,
    this.expenseReversalClick = 0,
  });

  // ── Derived helpers (the "system expected" math) ──────────────────────
  /// Expected cash in the drawer = the stored settlement's number when the drawer
  /// scope is known; otherwise the per-user sum ([userScopeSystemCash]).
  double get systemCash => drawerExpectedCash ?? userScopeSystemCash;

  /// Informational: opening + this user's own movements only (the old dialog figure).
  double get userScopeSystemCash =>
      openingBalance +
      salesCash +
      receiptCash +
      expenseReversalCash -
      returnsCash -
      expensesCash -
      paymentCash;

  /// Informational breakdown: net cash other users moved on the same drawer
  /// (positive = they added cash). 0 when the drawer scope is unknown.
  double get otherUsersCashNet =>
      drawerExpectedCash == null ? 0 : drawerExpectedCash! - userScopeSystemCash;

  double get systemBank =>
      salesBank + receiptBank + expenseReversalBank - returnsBank - expensesBank - paymentBank;

  double get systemClick =>
      salesClick + receiptClick + expenseReversalClick - returnsClick - expensesClick - paymentClick;

  /// AR-only movement. Positive = customers owe more to us (net credit
  /// sales). Negative = credit returns outweighed credit sales.
  double get systemCreditNet => salesCredit - returnsCredit;

  double get totalIncomeCash => salesCash + receiptCash;
  double get totalIncomeBank => salesBank + receiptBank;
  double get totalIncomeClick => salesClick + receiptClick;

  double get totalOutflowCash => returnsCash + expensesCash + paymentCash;
  double get totalOutflowBank => returnsBank + expensesBank + paymentBank;
  double get totalOutflowClick => returnsClick + expensesClick + paymentClick;
}

class ShiftReportDto {
  final int id;
  final DateTime startTime;
  final DateTime? endTime;
  final String userName;
  final double openingBalance;
  final double? expectedCash;
  final double? actualCash;
  final double? variance;
  final String status;
  final String? notes;
  // Feature 017 — exposed so the shifts report screen can filter
  // client-side by branch / region without changing the DAO query.
  final int? branchId;

  /// Owner of the shift. Needed to recompute a closed shift's aggregates,
  /// which are scoped per user.
  final int userId;

  /// v151 — raw JSON of the figures the closing report was printed from,
  /// or null for shifts closed before the column existed (those are
  /// recomputed and labelled as such).
  final String? closingSnapshot;

  ShiftReportDto({
    required this.id,
    required this.startTime,
    this.endTime,
    required this.userName,
    required this.openingBalance,
    this.expectedCash,
    this.actualCash,
    this.variance,
    required this.status,
    this.notes,
    this.branchId,
    this.userId = 0,
    this.closingSnapshot,
  });
}

/// Stable machine code for a refused ordinary close of a shift whose expected
/// cash is negative (owner decision 2026-12-17, defect 376).
const String kShiftExpectedNegativeCode = 'shift_expected_negative';

/// An ordinary close was refused: the drawer paid out more than it took in
/// (cash returns exceeded receipts). Only the manager's force close — with a
/// written reason — may settle such a shift. Nothing was written.
class ShiftExpectedNegativeException implements Exception {
  final double expectedCash;
  const ShiftExpectedNegativeException(this.expectedCash);

  /// One definition of "negative": a sub-minor-unit float residue is not.
  static bool violates(double expectedCash) =>
      FinancialUtils.round(expectedCash) < 0;

  static const String userMessage =
      'المتوقع في هذه الوردية سالب (مرتجعات نقدية فاقت المقبوض). '
      'لا تُغلق من هنا: يغلقها المدير بالإغلاق القسري مع سبب';

  String get message => userMessage;

  @override
  String toString() => userMessage;
}

/// PIR-06: Internal result DTO for shift settlement step
class _ShiftSettlementResult {
  final double variance;
  final List<SafeTransactionData> transactions;

  /// الدرجُ الذي حُسب عليه [variance] — يُكتب عليه صفُّ التسوية كي لا يبقى
  /// الفرقُ في الأستاذ بلا طرفٍ في الخزنة. `null` حين لا درجَ نقديّاً أصلاً.
  final int? drawerSafeId;

  const _ShiftSettlementResult({
    required this.variance,
    required this.transactions,
    this.drawerSafeId,
  });
}
