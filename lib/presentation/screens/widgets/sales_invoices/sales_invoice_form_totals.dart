// Ø£Ø±Ù‚Ø§Ù…Ù Ù†Ù…ÙˆØ°Ø¬ ÙØ§ØªÙˆØ±Ø© Ø§Ù„Ù…Ø¨ÙŠØ¹Ø§Øª Ø§Ù„Ù‚Ø¯ÙŠÙ… (ØªØ­ÙˆÙŠÙ„Ù Ø¹Ø±Ø¶ Ø³Ø¹Ø±ØŒ ØªØ¹Ø¯ÙŠÙ„Ù Ø¹Ø±Ø¶ØŒ Ù…Ø±ØªØ¬Ø¹) â€”
// Ø¨Ø§Ù„Ù…Ø­Ø±Ù‘Ùƒ Ø§Ù„Ù…Ø´ØªØ±Ùƒ `FinancialUtils.calculateInvoiceTotals` Ù†ÙØ³ÙÙ‡ Ø§Ù„Ø°ÙŠ ØªØ­ÙØ¸ Ø¨Ù‡
// `completeSalesTransaction`ØŒ ÙˆØ¨Ø¥Ø¹Ø¯Ø§Ø¯ Â«Ø§Ù„Ø£Ø³Ø¹Ø§Ø± Ø´Ø§Ù…Ù„Ø© Ø§Ù„Ø¶Ø±ÙŠØ¨Ø©Â».
//
// Ù‚Ø±Ø§Ø±Ù Ø§Ù„Ù…Ø§Ù„Ùƒ 2026-11-20: Ø§Ù„Ø®ØµÙ…Ù Ù‚Ø¨Ù„ Ø§Ù„Ø¶Ø±ÙŠØ¨Ø©ØŒ ÙŠÙÙˆØ²ÙŽÙ‘Ø¹ Ù†Ø³Ø¨ÙŠÙ‘Ø§Ù‹ ÙˆØ§Ù„Ø¨Ø§Ù‚ÙŠ Ù„Ù„Ø³Ø·Ø±
// Ø§Ù„Ø£ÙƒØ¨Ø±ØŒ ÙˆJOD Ø«Ù„Ø§Ø«Ù Ø®Ø§Ù†Ø§Øª. ÙˆØ´Ø§Ù…Ù„Ù Ø§Ù„Ø¶Ø±ÙŠØ¨Ø©: ØªÙØ³ØªØ®Ø±ÙŽØ¬ Ø§Ù„Ø¶Ø±ÙŠØ¨Ø©Ù Ù…Ù† Ø§Ù„Ø³Ø¹Ø± ÙˆÙŠØ®Ø±Ø¬
// Ø§Ù„ÙØ±Ø¹ÙŠÙÙ‘ Ø¨Ù„Ø§ Ø¶Ø±ÙŠØ¨Ø©Ù ÙƒÙ…Ø§ ÙŠØ­ÙØ¸Ù‡ Ø§Ù„Ù…Ù†Ø³Ù‘Ù‚ (`subtotal âˆ’ tax`).
import 'package:picpos_erp/core/utils/financial_utils.dart';
import 'package:picpos_erp/core/tax/effective_item_tax_rate.dart';

/// Ù…Ø§ ÙŠØ¹Ø±Ø¶Ù‡ Ø§Ù„Ù†Ù…ÙˆØ°Ø¬Ù: Ø§Ù„ÙØ±Ø¹ÙŠÙÙ‘ ÙˆØ§Ù„Ø¶Ø±ÙŠØ¨Ø©Ù ÙˆØ§Ù„ØµØ§ÙÙŠ.
typedef LegacySalesTotals = ({double subtotal, double tax, double total});

/// [items]: Ø®Ø±Ø§Ø¦Ø·Ù Ø§Ù„Ù†Ù…ÙˆØ°Ø¬ (`quantity`ØŒ `unitPrice`ØŒ `taxRate`ØŒ `productId`).
/// [systemTaxRate] ÙƒØ³Ø±ÙŒ (0.16) ÙƒÙ…Ø§ ÙŠÙ…Ø±Ù‘Ø±Ù‡ Ø§Ù„Ù…Ù†Ø§Ø¯ÙŠ.
LegacySalesTotals legacySalesTotals({
  required List<Map<String, dynamic>> items,
  required double discount,
  required bool taxEnabled,
  required double systemTaxRate,
  required Set<int> exemptProductIds,
  required bool pricesIncludeTax,
}) {
  final companyDefault = systemTaxRate * 100;
  final totals = FinancialUtils.calculateInvoiceTotals(
    items: [
      for (final item in items)
        (
          quantity: item['quantity'] as double,
          unitPrice: item['unitPrice'] as double,
          taxRatePercent: taxEnabled
              ? effectiveItemTaxRate(
                  rate: item['taxRate'] as double,
                  exempt: exemptProductIds.contains(item['productId']),
                  companyDefault: companyDefault,
                )
              : 0.0,
        ),
    ],
    globalDiscountAmount: discount,
    pricesIncludeTax: pricesIncludeTax,
  );
  return (
    subtotal: pricesIncludeTax
        ? FinancialUtils.round(totals.subtotal - totals.totalTax)
        : totals.subtotal,
    tax: totals.totalTax,
    total: totals.grandTotal,
  );
}
