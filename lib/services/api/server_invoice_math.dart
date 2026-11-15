// ═══════════════════════════════════════════════════════════════════════════
// SERVER INVOICE MATH — حسابُ الخادم لسلّة بيعٍ/عرضِ سعرٍ (مصدرٌ واحد)
// ═══════════════════════════════════════════════════════════════════════════
//
// Extracted verbatim from the sales `totals_mismatch` guard so the sales
// writer and the quotation writer (DEFECT-063/065) run ONE computation:
// `CalculateInvoiceTotalsUseCase` over `CartItemEntity` lines, honouring the
// per-product tax exemption and the `prices_include_tax` setting.

import '../../data/database/database.dart';
import '../../domain/entities/cart_item_entity.dart';
import '../../domain/usecases/sales/calculate_invoice_totals_usecase.dart';
import 'server_totals_guard.dart';
export '../../domain/usecases/sales/calculate_invoice_totals_usecase.dart' show InvoiceTotals;

/// Server-side cart lines + their totals.
class ServerInvoiceMath {
  const ServerInvoiceMath({
    required this.items,
    required this.totals,
    required this.pricesIncludeTax,
  });

  final List<CartItemEntity> items;
  final InvoiceTotals totals;
  final bool pricesIncludeTax;

  /// Subtotal as the client reports it (net of VAT when prices include it).
  double get subtotal =>
      pricesIncludeTax ? totals.subtotal - totals.taxAmount : totals.subtotal;
}

/// Recomputes [lines] (`unitPrice`, `quantity`, `discount` %, `taxRate`) from
/// scratch. [clientDiscount] is the document-level discount the user entered
/// (it includes the line discounts; a missing value means no extra discount).
Future<ServerInvoiceMath> computeServerInvoiceMath(
  AppDatabase db,
  List<({int productId, Map<String, dynamic> data})> lines,
  double? clientDiscount,
) async {
  final exemptProductIds = await db.getTaxExemptProductIds(
    lines.map((line) => line.productId),
  );
  final calculationItems = lines.map((line) {
    final raw = line.data;
    return CartItemEntity(
      productId: line.productId,
      productName: raw['productName'] as String? ?? '',
      productCode: raw['productCode'] as String? ?? '',
      quantity: (finiteAmount(raw['quantity']) ?? 0),
      unitPrice: (finiteAmount(raw['unitPrice']) ?? 0),
      discountPercent: finiteAmount(raw['discount']) ?? 0,
      taxRate: finiteAmount(raw['taxRate']) ?? 0,
      taxExempt: exemptProductIds.contains(line.productId),
    );
  }).toList();
  final pricesIncludeTax =
      await db.getSettingValue('prices_include_tax') == 'true';
  final lineDiscountTotal = calculationItems.fold<double>(
    0,
    (sum, item) => sum + item.discountAmount,
  );
  final invoiceDiscount = clientDiscount == null
      ? 0.0
      : (clientDiscount - lineDiscountTotal)
            .clamp(0.0, double.infinity)
            .toDouble();
  final totals = CalculateInvoiceTotalsUseCase().execute(
    items: calculationItems,
    invoiceDiscountAmount: invoiceDiscount,
    pricesIncludeTax: pricesIncludeTax,
  );
  return ServerInvoiceMath(
    items: calculationItems,
    totals: totals,
    pricesIncludeTax: pricesIncludeTax,
  );
}
