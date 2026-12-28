// The unit costs of a purchase-invoice edit, split out of
// purchases_repository_impl.dart (file-size ratchet).
part of 'purchases_repository_impl.dart';

extension _PurchaseEditCosts on PurchasesRepositoryImpl {
  /// Base-unit cost of each line of [params], after the check of who may change
  /// it; a cost that only repeats the stored one stays exact.
  Future<List<double>> _checkedEditCosts(
      UpdatePurchaseInvoiceParams params) async {
    final lines = params.items;
    if (lines == null) return const [];
    final policy = PurchaseCostPolicy(_db);
    final costs = await policy.keepStoredCosts(
      params.userId,
      [
        for (final i in lines)
          (
            productId: i.productId,
            quantity: i.stockQuantity,
            unitCost: i.stockUnitCost,
          ),
      ],
      invoiceId: params.invoiceId,
      priced: true, // the form always sends its line totals
    );
    await policy.enforce(params.userId, [
      for (final (n, i) in lines.indexed)
        (productId: i.productId, unitCost: costs[n]),
    ], invoiceId: params.invoiceId);
    return costs;
  }
}
