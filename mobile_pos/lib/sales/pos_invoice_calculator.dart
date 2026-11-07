import 'dart:math' as math;

/// Sale line fields used by both the local preview and the M1 create payload.
class PosSaleLine {
  const PosSaleLine({
    required this.productId,
    required this.quantity,
    required this.unitPrice,
    this.discountPercent = 0,
    this.taxRate = 0,
    this.taxExempt = false,
    this.quantityInBase = 1,
  });

  final int productId;
  final double quantity;
  final double unitPrice;
  final double discountPercent;
  final double taxRate;
  final bool taxExempt;
  final double quantityInBase;
}

class PosInvoiceTotals {
  const PosInvoiceTotals({
    required this.subtotal,
    required this.discount,
    required this.tax,
    required this.total,
    required this.items,
  });

  final double subtotal;
  final double discount;
  final double tax;
  final double total;
  final List<Map<String, Object?>> items;

  Map<String, Object?> toPreviewFields({required bool pricesIncludeTax}) => {
    'subtotal': subtotal,
    'discount': discount,
    'tax': tax,
    'total': total,
    'pricesIncludeTax': pricesIncludeTax,
    'items': [
      for (final item in items) Map<String, Object?>.of(item)..remove('net'),
    ],
  };
}

/// Pure-Dart port of the mobile POS subset of the desktop invoice arithmetic.
/// Keep the rounding sequence in sync with FinancialUtils and
/// CalculateInvoiceTotalsUseCase: rounded line bases, percentage line discounts,
/// proportionally allocated invoice discount, and inclusive-tax extraction.
class PosInvoiceCalculator {
  PosInvoiceCalculator._();

  static PosInvoiceTotals calculate({
    required List<PosSaleLine> lines,
    required bool pricesIncludeTax,
    required int decimals,
    double invoiceDiscountAmount = 0,
    double deliveryFee = 0,
    double roundingAdjustment = 0,
  }) {
    final precision = decimals.clamp(0, 6);
    final multiplier = math.pow(10, precision).toDouble();
    double round(double value) {
      if (!value.isFinite) return value;
      final normalized = double.parse(value.toStringAsFixed(10));
      return (normalized * multiplier).roundToDouble() / multiplier;
    }

    final grossLines = lines
        .map((line) => round(line.quantity * line.unitPrice))
        .toList();
    final grossSubtotal = round(grossLines.fold<double>(0, (a, b) => a + b));
    final lineDiscounts = List<double>.generate(lines.length, (index) {
      final percent = lines[index].discountPercent;
      if (percent <= 0) return 0;
      return round(grossLines[index] * (percent / 100));
    });
    final afterLineDiscount = round(
      grossLines.fold<double>(0, (sum, value) => sum + value) -
          lineDiscounts.fold<double>(0, (sum, value) => sum + value),
    );
    final invoiceDiscount = round(
      invoiceDiscountAmount.clamp(0, afterLineDiscount).toDouble(),
    );
    final headerNet = round(afterLineDiscount - invoiceDiscount);
    final grossBase = grossLines.asMap().entries.fold<double>(
      0,
      (sum, entry) => sum + entry.value - lineDiscounts[entry.key],
    );
    final ratio = grossBase > 0 ? headerNet / grossBase : 0.0;
    final lineNets = <double>[];
    for (var i = 0; i < grossLines.length; i++) {
      lineNets.add(round((grossLines[i] - lineDiscounts[i]) * ratio));
    }
    if (lineNets.isNotEmpty) {
      final largest = grossLines.indexOf(grossLines.reduce(math.max));
      final remainder = round(
        headerNet - lineNets.fold<double>(0, (sum, value) => sum + value),
      );
      lineNets[largest] = round(lineNets[largest] + remainder);
    }

    final lineTaxes = <double>[];
    for (var i = 0; i < lines.length; i++) {
      final rate = lines[i].taxExempt ? 0.0 : lines[i].taxRate;
      if (rate <= 0) {
        lineTaxes.add(0);
      } else if (pricesIncludeTax) {
        final net = round(lineNets[i] / (1 + rate / 100));
        lineTaxes.add(round(lineNets[i] - net));
        lineNets[i] = net;
      } else {
        lineTaxes.add(round(lineNets[i] * (rate / 100)));
      }
    }
    final totalTax = round(
      lineTaxes.fold<double>(0, (sum, value) => sum + value),
    );
    final taxableBase = pricesIncludeTax
        ? lineNets.fold<double>(0, (sum, value) => sum + value) + totalTax
        : headerNet + totalTax;
    final grandTotal = round(taxableBase + deliveryFee + roundingAdjustment);
    final items = <Map<String, Object?>>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final taxRate = line.taxExempt ? 0.0 : line.taxRate;
      items.add({
        'productId': line.productId,
        'quantity': line.quantity,
        'unitPrice': line.unitPrice,
        'discount': line.discountPercent,
        'taxRate': taxRate,
        'taxAmount': lineTaxes[i],
        'total': round(lineNets[i] + lineTaxes[i]),
        'net': lineNets[i],
        'quantityInBase': line.quantityInBase,
      });
    }
    return PosInvoiceTotals(
      subtotal: pricesIncludeTax
          ? round(grossSubtotal - totalTax)
          : grossSubtotal,
      discount: round(
        invoiceDiscount +
            lineDiscounts.fold<double>(0, (sum, value) => sum + value),
      ),
      tax: totalTax,
      total: grandTotal,
      items: List.unmodifiable(items),
    );
  }
}
