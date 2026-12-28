// A quotation's lines are saved with the figures the main recomputes
// (`enforceServerQuotationTotals`): the effective rate, the shop's «prices
// include tax» setting and the header discount shared over the lines.
// `CartItemEntity.total` knows neither of the last two, so the line totals
// travel beside the items.
import '../../../../core/tax/effective_item_tax_rate.dart';
import '../../../../core/utils/financial_utils.dart';
import '../../../../data/providers/providers.dart';
import '../../../../domain/entities/cart_item_entity.dart';
import '../../../../domain/models/default_tax_rate.dart';
import '../../../../domain/usecases/sales/calculate_invoice_totals_usecase.dart';

typedef QuotationSaveLines = ({
  List<CartItemEntity> items,
  List<double> lineTotals,
});

/// [formItems] are the sales forms' line maps (`productId`, `productName`,
/// `quantity`, `unitPrice`, `taxRate`, and `taxEnabled: false` for a line with
/// tax switched off). [discount] is the document discount.
Future<QuotationSaveLines> quotationSaveLines(
  AppDatabase db,
  List<Map<String, dynamic>> formItems, {
  required double discount,
}) async =>
    (await _priced(
      db,
      [
        for (final item in formItems)
          CartItemEntity(
            productId: item['productId'] as int,
            productName: item['productName'] as String,
            productCode: '',
            quantity: item['quantity'] as double,
            unitPrice: item['unitPrice'] as double,
            taxRate: item['taxRate'] as double,
            selectedUnitName: item['selectedUnitName'] as String?,
            quantityInBase: (item['quantityInBase'] as double?) ?? 1.0,
          ),
      ],
      taxed: (i) => formItems[i]['taxEnabled'] != false,
      discountAmount: discount,
    ))
        .lines;

/// The quick sale's cart as a quotation: its lines and its header. A price the
/// cashier typed becomes the line's price, since a quotation has no other.
/// [subtotal] is net of the tax inside the prices, as every form saves it.
Future<({QuotationSaveLines lines, InvoiceTotals totals, double subtotal})>
    quotationSaveCart(
  AppDatabase db,
  List<CartItemEntity> cart, {
  required bool taxEnabled,
  double discountPercent = 0,
  double? discountAmount,
}) =>
        _priced(
          db,
          [
            for (final item in cart)
              item.copyWith(unitPrice: item.effectivePrice),
          ],
          taxed: (_) => taxEnabled,
          discountPercent: discountPercent,
          discountAmount: discountAmount,
        );

Future<({QuotationSaveLines lines, InvoiceTotals totals, double subtotal})>
    _priced(
  AppDatabase db,
  List<CartItemEntity> items, {
  required bool Function(int index) taxed,
  double discountPercent = 0,
  double? discountAmount,
}) async {
  final exempt = await db
      .getTaxExemptProductIds([for (final item in items) item.productId]);
  final companyDefault = await readDefaultTaxPercent(db.getSettingValue);
  final pricesIncludeTax =
      await db.getSettingValue('prices_include_tax') == 'true';
  final lines = [
    for (final (i, item) in items.indexed)
      item.copyWith(
        taxRate: !taxed(i)
            ? 0
            : effectiveItemTaxRate(
                rate: item.taxRate,
                exempt: item.taxExempt || exempt.contains(item.productId),
                companyDefault: companyDefault,
              ),
      ),
  ];
  final totals = CalculateInvoiceTotalsUseCase().execute(
    items: lines,
    invoiceDiscountPercent: discountPercent,
    invoiceDiscountAmount: discountAmount,
    pricesIncludeTax: pricesIncludeTax,
  );
  return (
    lines: (
      items: [
        for (var i = 0; i < lines.length; i++)
          lines[i].copyWith(taxAmount: totals.lineTaxes[i]),
      ],
      lineTotals: [
        for (var i = 0; i < lines.length; i++)
          FinancialUtils.round(totals.lineNets[i] + totals.lineTaxes[i]),
      ],
    ),
    totals: totals,
    subtotal: pricesIncludeTax
        ? FinancialUtils.round(totals.subtotal - totals.taxAmount)
        : totals.subtotal,
  );
}