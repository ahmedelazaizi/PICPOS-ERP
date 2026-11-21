import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import 'server_totals_guard.dart';

/// Derived purchase-return cost base and any client figures that disagree.
class ServerPurchaseReturnTotals {
  const ServerPurchaseReturnTotals({
    required this.total,
    required this.mismatch,
    required this.originalLines,
    this.amountByProduct = const {},
  });

  /// DEFECT-096 (B): قيمةُ المرتجَع لكل صنف — توزّع دائنَ المخزون بحسب النوع.
  final Map<int, double> amountByProduct;
  final double total;
  final List<String> mismatch;
  final List<PurchaseInvoiceItem?> originalLines;
}

class ExistingPurchaseReturnAllocation {
  const ExistingPurchaseReturnAllocation(this.original, this.quantity);

  final PurchaseInvoiceItem original;
  final double quantity;
}

class ExistingPurchaseReturnTotals {
  const ExistingPurchaseReturnTotals({
    required this.total,
    required this.tax,
    required this.allocations,
  });

  final double total;
  final double tax;
  final List<ExistingPurchaseReturnAllocation> allocations;
}

ExistingPurchaseReturnTotals deriveExistingPurchaseReturnTotals({
  required List<PurchaseInvoiceItem> originalItems,
  required List<StockMovement> movements,
}) {
  final netByProductCost = <(int, double), double>{};
  for (final movement in movements) {
    final key = (movement.productId, movement.unitCost);
    netByProductCost.update(
      key,
      (quantity) => quantity + movement.quantity,
      ifAbsent: () => movement.quantity,
    );
  }
  final allocations = <ExistingPurchaseReturnAllocation>[];
  var total = 0.0;
  var tax = 0.0;
  for (final original in originalItems) {
    final key = (original.productId, original.unitCost);
    final net = netByProductCost[key] ?? 0.0;
    final available = net < 0 ? -net : 0.0;
    final returned = available > original.quantity ? original.quantity : available;
    if (returned <= 0.001) continue;
    allocations.add(ExistingPurchaseReturnAllocation(original, returned));
    total += returned * original.unitCost;
    if (original.quantity > 0) {
      tax += original.taxAmount * (returned / original.quantity);
    }
    netByProductCost[key] = net + returned;
  }
  return ExistingPurchaseReturnTotals(
    total: FinancialUtils.round(total),
    tax: FinancialUtils.round(tax),
    allocations: allocations,
  );
}

ServerPurchaseReturnTotals deriveServerPurchaseReturnTotals({
  required List<Map<String, dynamic>> rawItems,
  required List<int?> productIds,
  required List<PurchaseInvoiceItem> originalItems,
  required Map<String, dynamic> request,
}) {
  var total = 0.0;
  final amountByProduct = <int, double>{};
  final mismatch = <String>[];
  final originalByProduct = <int, List<PurchaseInvoiceItem>>{};
  for (final original in originalItems) {
    originalByProduct.putIfAbsent(original.productId, () => []).add(original);
  }
  final occurrenceByProduct = <int, int>{};
  final matchedOriginals = <PurchaseInvoiceItem?>[];
  for (var i = 0; i < rawItems.length; i++) {
    final raw = rawItems[i];
    final productId = productIds[i];
    final occurrence = productId == null ? 0 : occurrenceByProduct.update(
      productId,
      (count) => count + 1,
      ifAbsent: () => 0,
    );
    final originalLinesForProduct = productId == null
        ? null
        : originalByProduct[productId];
    final original = originalLinesForProduct == null ||
            occurrence >= originalLinesForProduct.length
        ? null
        : originalLinesForProduct[occurrence];
    matchedOriginals.add(original);
    if (original == null) {
      mismatch.add('items[$i].productId');
      continue;
    }
    final quantity = double.tryParse('${raw['returnQuantity']}') ?? 0.0;
    if (raw['unitCost'] != null &&
        suppliedAmountDiffers(raw['unitCost'], original.unitCost)) {
      mismatch.add('items[$i].unitCost');
    }
    if (quantity > 0 && quantity.isFinite) {
      final lineAmount = FinancialUtils.round(quantity * original.unitCost);
      total += lineAmount;
      amountByProduct.update(original.productId, (v) => v + lineAmount,
          ifAbsent: () => lineAmount);
    }
  }
  total = FinancialUtils.round(total);
  if (request['totalReturn'] != null &&
      suppliedAmountDiffers(request['totalReturn'], total)) {
    mismatch.add('totalReturn');
  }
  return ServerPurchaseReturnTotals(
    total: total,
    mismatch: mismatch,
    originalLines: matchedOriginals,
    amountByProduct: amountByProduct,
  );
}
