// What undoing the standing returns of a purchase gives back. Plain library (not
// a `part`), so the size-ratcheted database files do not grow.
import 'package:drift/drift.dart';

import '../../../domain/models/purchase_return_settlement.dart';
import '../database.dart';

extension PurchaseReturnReversal on AppDatabase {
  /// The supplier-account and cash parts the standing returns of [invoice]
  /// posted, [net] + [vat] in all.
  ///
  /// Read from their rows: `paid` may have changed since (a returned cheque),
  /// and two partial returns were split one at a time, so the split computed
  /// from today's `paid` can differ from the entries being reversed. It is used
  /// only where the rows do not add up to the return (an older version).
  Future<({double ap, double cash})> purchaseReturnToReverse(
    PurchaseInvoiceData invoice, {
    required double net,
    required double vat,
  }) async {
    // ما كان سيُقسَم لو لم يُرجَع شيء: الصفوفُ المعكوسةُ هي المرتجعاتُ نفسُها.
    final computed = resolvePurchaseReturnSettlement(
      returnNet: net,
      returnVat: vat,
      openRemaining: invoice.total - invoice.paid,
    );
    final row = await customSelect(
      '''
      SELECT COALESCE(SUM(CASE category
               WHEN 'purchase_return_balance' THEN amount
               WHEN 'purchase_return_balance_reverse' THEN -amount
               ELSE 0 END), 0.0) AS ap,
             COALESCE(SUM(CASE category
               WHEN 'purchase_return' THEN amount
               WHEN 'purchase_return_reverse' THEN -amount
               ELSE 0 END), 0.0) AS cash
      FROM safe_transactions
      WHERE reference_id = ? AND deleted_at IS NULL
        AND reference_type IN ('purchase_return', 'purchase_return_reverse')
      ''',
      variables: [Variable<int>(invoice.id)],
      readsFrom: {safeTransactions},
    ).getSingle();
    final ap = asNumOrNull(row.data['ap'])?.toDouble() ?? 0;
    final cash = asNumOrNull(row.data['cash'])?.toDouble() ?? 0;
    final posted =
        ap >= 0 && cash >= 0 && (ap + cash - computed.gross).abs() <= 0.01;
    return posted
        ? (ap: ap, cash: cash)
        : (ap: computed.apPortion, cash: computed.cashPortion);
  }
}
