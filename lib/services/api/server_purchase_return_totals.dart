import '../../core/utils/financial_utils.dart';
import '../../data/database/daos/purchase_return_values.dart';
import '../../data/database/database.dart';
import 'server_totals_guard.dart';

/// Derived purchase-return cost base and any client figures that disagree.
class ServerPurchaseReturnTotals {
  const ServerPurchaseReturnTotals({
    required this.total,
    required this.mismatch,
    required this.originalLines,
    required this.returnCosts,
    this.amountByProduct = const {},
  });

  /// تكلفةُ وحدةِ المرتجَع لكل بند = قيمتُه المقرَّبة ÷ كمّيّته، فتحمل حركةُ
  /// المخزون قيمةَ القيد. `null` ⇒ لا سطرَ أصليّاً أو لا كمّيّة.
  final List<double?> returnCosts;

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

  double get amount => purchaseReturnLineAmount(
      unitCost: original.unitCost, quantity: quantity);

  /// ما قيّدته مرتجعاتُ السطر القائمةُ ÷ كمّيّتها.
  double get unitCost => amount / quantity;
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
  final returnedByLine = returnedQuantityByPurchaseLine(
    originalItems: originalItems,
    movements: movements,
  );
  final allocations = <ExistingPurchaseReturnAllocation>[];
  var total = 0.0;
  var tax = 0.0;
  for (final original in originalItems) {
    final returned = returnedByLine[original.id];
    if (returned == null) continue;
    final allocation = ExistingPurchaseReturnAllocation(original, returned);
    allocations.add(allocation);
    total += allocation.amount;
    if (original.quantity > 0) {
      tax += original.taxAmount * (returned / original.quantity);
    }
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

  /// ما رُدّ من كلِّ سطرٍ أصليٍّ قبل هذا الطلب؛ فارغٌ حين يُعكس القائمُ أوّلاً.
  Map<int, double> returnedBefore = const {},
}) {
  var total = 0.0;
  var atShownCosts = 0.0;
  final returnCosts = List<double?>.filled(rawItems.length, null);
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
      final lineAmount = purchaseReturnLineAmount(
        unitCost: original.unitCost,
        quantity: quantity,
        returnedBefore: returnedBefore[original.id] ?? 0,
      );
      returnCosts[i] = lineAmount / quantity;
      total += lineAmount;
      atShownCosts += quantity * FinancialUtils.round(original.unitCost);
      amountByProduct.update(original.productId, (v) => v + lineAmount,
          ifAbsent: () => lineAmount);
    }
  }
  total = FinancialUtils.round(total);
  // العميلُ يجمع كمّيّةً × تكلفةً بلا تقريبِ كلِّ سطر، فيفترق حتى فلسٍ لكل سطر.
  // ومن جمع بالتكلفة كما عُرضت له (3.333 لا 10 ÷ 3) يُقبل مجموعُه، والقيدُ بأرقام
  // الرئيسي.
  final supplied = finiteAmount(request['totalReturn']);
  final room = kServerTotalsTolerance +
      rawItems.length * 2 * FinancialUtils.halfMinorUnit;
  if (request['totalReturn'] != null &&
      (supplied == null ||
          ((supplied - total).abs() > room &&
              (supplied - atShownCosts).abs() > room))) {
    mismatch.add('totalReturn');
  }
  return ServerPurchaseReturnTotals(
    total: total,
    mismatch: mismatch,
    originalLines: matchedOriginals,
    returnCosts: returnCosts,
    amountByProduct: amountByProduct,
  );
}
