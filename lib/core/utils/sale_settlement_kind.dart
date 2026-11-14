// ═══════════════════════════════════════════════════════════════════════════
// SaleSettlementKind — ONE rule that chooses the cash vs credit sale posting
// (N2 / DEFECT-021). Before this file four places decided it differently:
//   * creation  (dispatchSaleAutoPost):      paid == 0 || paymentMethod=='credit'
//   * repair    (repostOrphanedSalesInvoices): ANY remainder ⇒ credit
//   * edit      (sales_repository_impl):     paymentMethod == 'cash'
//   * edit DAOs (sales_invoice_edit_dao …):  paymentMethod == 'credit'
// so the same invoice could be re-posted to a different account set (a 40-of-100
// bank part-payment re-posted as «credit» landed its 40 on the cash safe).
// Pure and dependency-free so every path (and its test) shares it.
// ═══════════════════════════════════════════════════════════════════════════

/// Which sale posting an invoice needs.
enum SaleSettlementKind {
  /// Nothing is owed: fully paid, over-paid (change given) or a zero total.
  /// Posted by `autoPostCashSale`.
  cash,

  /// Nothing was collected (or the invoice is explicitly on credit) and an
  /// amount remains: receivable for the rest. Posted by `autoPostCreditSale`.
  credit,

  /// Part collected, the rest on account. Posted by `autoPostCashSale`, which
  /// splits the collected part by payment method and books the remainder.
  mixed,
}

/// Tolerance below which a remainder is rounding dust, not a debt (matches the
/// `0.01` used by createSalesInvoice's status rule).
const double kSettlementEpsilon = 0.01;

/// Classifies one invoice. [roundingAdjustment] is the already-recorded
/// rounding difference (collected is rounded while [total] is not), so a
/// rounded-down cash sale is not misread as «has a remainder».
/// [paymentMethod] only matters for an explicit `credit` invoice that still
/// has a remainder.
SaleSettlementKind classifySettlement({
  required double paid,
  required double total,
  double roundingAdjustment = 0,
  String? paymentMethod,
}) {
  final remaining = total - paid - roundingAdjustment;
  if (remaining <= kSettlementEpsilon) return SaleSettlementKind.cash;
  if (paid.abs() < 0.005 || paymentMethod == 'credit') {
    return SaleSettlementKind.credit;
  }
  return SaleSettlementKind.mixed;
}

/// True when the credit poster (`autoPostCreditSale`) is the right one.
bool usesCreditPosting(SaleSettlementKind kind) =>
    kind == SaleSettlementKind.credit;
