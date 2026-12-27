import '../../../core/tax/effective_item_tax_rate.dart';
import '../../../core/utils/financial_utils.dart';
import '../../../core/utils/number_utils.dart';
import '../../entities/cart_item_entity.dart';

/// Use case for calculating invoice totals
///
/// Pure business logic - no UI or database dependencies
class CalculateInvoiceTotalsUseCase {
  /// خصمُ فاتورةٍ بمبلغٍ ثابت بعد القصّ: `[0, base]` (قاعدةٌ غير موجبة ⇒ ٠).
  static double clampInvoiceDiscountAmount(double amount, double base) {
    if (base <= 0 || amount <= 0) return 0;
    return FinancialUtils.round(amount > base ? base : amount);
  }

  /// Execute the use case
  ///
  /// Returns calculated totals for the given cart items
  InvoiceTotals execute({
    required List<CartItemEntity> items,
    double invoiceDiscountPercent = 0,
    double? invoiceDiscountAmount,
    double taxPercent = 0,
    bool taxEnabled = true,
    bool pricesIncludeTax = false,

    /// خصمُ نقاط الولاء (قبل الضريبة): يُضاف إلى خصم الفاتورة ويُقصّ عند ما
    /// تبقّى من القاعدة؛ يمرّ من المسار نفسه فتنقص الضريبةُ مع الوعاء.
    double loyaltyDiscountAmount = 0,
  }) {
    if (items.isEmpty) {
      return const InvoiceTotals.empty();
    }

    // سلّةٌ مختلطة (بيع + مرتجع بلا فاتورة): الأرقامُ **صافية** = بيع − مرتجع.
    // خصمُ الفاتورة ورسومُها على شقّ البيع وحدَه، والمرتجعُ بلا خصم فاتورة.
    // سلّةُ مرتجعٍ خالصة أو بيعٍ خالص تمرّ كما كانت بالحرف.
    final returnedLines =
        items.where((i) => i.itemType == CartItemType.returned).toList();
    if (returnedLines.isNotEmpty && returnedLines.length < items.length) {
      final sale = execute(
        items: items.where((i) => i.itemType != CartItemType.returned).toList(),
        invoiceDiscountPercent: invoiceDiscountPercent,
        invoiceDiscountAmount: invoiceDiscountAmount,
        taxPercent: taxPercent,
        taxEnabled: taxEnabled,
        pricesIncludeTax: pricesIncludeTax,
        loyaltyDiscountAmount: loyaltyDiscountAmount,
      );
      final ret = execute(
        items: returnedLines,
        taxPercent: taxPercent,
        taxEnabled: taxEnabled,
        pricesIncludeTax: pricesIncludeTax,
      );
      double net(double a, double b) => NumberUtils.roundCurrency(a - b);
      var saleLine = 0;
      var returnLine = 0;
      final lineNets = <double>[];
      final lineTaxes = <double>[];
      for (final item in items) {
        if (item.itemType == CartItemType.returned) {
          lineNets.add(ret.lineNets[returnLine]);
          lineTaxes.add(ret.lineTaxes[returnLine]);
          returnLine++;
        } else {
          lineNets.add(sale.lineNets[saleLine]);
          lineTaxes.add(sale.lineTaxes[saleLine]);
          saleLine++;
        }
      }
      return InvoiceTotals(
        itemCount: items.length,
        quantityTotal: sale.quantityTotal + ret.quantityTotal,
        subtotal: net(sale.subtotal, ret.subtotal),
        itemDiscounts: net(sale.itemDiscounts, ret.itemDiscounts),
        invoiceDiscount: sale.invoiceDiscount,
        totalDiscount: net(sale.totalDiscount, ret.totalDiscount),
        taxAmount: net(sale.taxAmount, ret.taxAmount),
        total: net(sale.total, ret.total),
        lineNets: lineNets,
        lineTaxes: lineTaxes,
      );
    }

    final subtotal = items.fold<double>(0, (sum, item) => sum + item.subtotal);
    final itemDiscounts = items.fold<double>(
      0,
      (sum, item) => sum + item.discountAmount,
    );
    final invoiceDiscountBase = FinancialUtils.round(subtotal - itemDiscounts);
    // خصمٌ بمبلغٍ ثابت (بند ٦ — ب) يتقدّم على النسبة، ويُخصم كما أُدخل ويُقصّ
    // عند القاعدة. النسبةُ تبقى كما كانت تماماً حين لا مبلغ.
    final manualInvoiceDiscount = invoiceDiscountAmount != null
        ? clampInvoiceDiscountAmount(invoiceDiscountAmount, invoiceDiscountBase)
        : FinancialUtils.round(
            invoiceDiscountBase * (invoiceDiscountPercent / 100),
          );
    final invoiceDiscount = FinancialUtils.round(
      manualInvoiceDiscount +
          clampInvoiceDiscountAmount(
            loyaltyDiscountAmount,
            invoiceDiscountBase - manualInvoiceDiscount,
          ),
    );
    final totals = FinancialUtils.calculateInvoiceTotals(
      items: items
          .map(
            (item) => (
              quantity: item.quantity,
              unitPrice: item.effectivePrice,
              taxRatePercent: taxEnabled
                  ? effectiveItemTaxRate(
                      rate: item.taxRate,
                      exempt: item.taxExempt,
                      companyDefault: taxPercent,
                    )
                  : 0.0,
            ),
          )
          .toList(),
      globalDiscountAmount: invoiceDiscount,
      lineDiscountAmounts: items.map((item) => item.discountAmount).toList(),
      pricesIncludeTax: pricesIncludeTax,
    );
    final taxAmount = taxEnabled ? totals.totalTax : 0.0;
    final total = totals.grandTotal;

    return InvoiceTotals(
      itemCount: items.length,
      quantityTotal: items.fold(0, (sum, item) => sum + item.quantity),
      subtotal: NumberUtils.roundCurrency(subtotal),
      itemDiscounts: NumberUtils.roundCurrency(itemDiscounts),
      invoiceDiscount: invoiceDiscount,
      totalDiscount: NumberUtils.roundCurrency(itemDiscounts + invoiceDiscount),
      taxAmount: taxAmount,
      total: total,
      lineNets: totals.lineNets,
      lineTaxes: taxEnabled ? totals.lineTaxes : List.filled(items.length, 0.0),
    );
  }
}

/// Invoice totals result
class InvoiceTotals {
  final int itemCount;
  final double quantityTotal;
  final double subtotal;
  final double itemDiscounts;
  final double invoiceDiscount;
  final double totalDiscount;
  final double taxAmount;
  final double total;
  final List<double> lineNets;
  final List<double> lineTaxes;

  const InvoiceTotals({
    required this.itemCount,
    required this.quantityTotal,
    required this.subtotal,
    required this.itemDiscounts,
    required this.invoiceDiscount,
    required this.totalDiscount,
    required this.taxAmount,
    required this.total,
    required this.lineNets,
    required this.lineTaxes,
  });

  const InvoiceTotals.empty()
    : itemCount = 0,
      quantityTotal = 0,
      subtotal = 0,
      itemDiscounts = 0,
      invoiceDiscount = 0,
      totalDiscount = 0,
      taxAmount = 0,
      total = 0,
      lineNets = const [],
      lineTaxes = const [];

  /// Calculate change for given payment
  double changeFor(double paid) =>
      NumberUtils.roundCurrency(paid > total ? paid - total : 0);

  /// Calculate remaining balance
  double remainingFor(double paid) =>
      NumberUtils.roundCurrency(paid >= total ? 0 : total - paid);
}
