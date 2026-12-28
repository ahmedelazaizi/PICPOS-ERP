// ═══════════════════════════════════════════════════════════════════════════
// SERVER DOCUMENT TOTALS — عروضُ الأسعار وأوامرُ الشراء/البيع (DEFECT-063)
// ═══════════════════════════════════════════════════════════════════════════
//
// The document writers in `api_data_documents.dart` read `taxAmount`, line
// `total` and the header `subtotal/tax/total` straight from the request. These
// helpers derive them from the user's INPUTS (quantity, unit price/cost, line
// discount, document discount) and canonicalise the request maps IN PLACE, so
// the handler keeps reading the same keys and now stores the server's figures.
// A figure the client SENT that disagrees (beyond currency rounding) → 422
// `totals_mismatch`, nothing stored; a figure it did not send is filled in.

import 'package:shelf/shelf.dart' show Response;

import '../../core/tax/effective_item_tax_rate.dart';
import '../../core/utils/financial_utils.dart';
import '../../data/database/database.dart';
import 'server_invoice_math.dart';
import 'server_totals_guard.dart';

/// Resolves a request line to a server product id (handler-specific FK rules).
typedef ServerLineResolver = Future<int?> Function(Map<String, dynamic> line);

List<Map<String, dynamic>> _lineMaps(Object? raw) => [
  for (final r in (raw as List? ?? const [])) r as Map<String, dynamic>,
];

/// Quotation create/update: mutates [data] (header + `items`) in place.
///
/// Rule = the sales one (`CalculateInvoiceTotalsUseCase`): line discount is a
/// PERCENT, tax = rate × (qty × price − discount), the rate being the server's
/// (`effectiveItemTaxRate`: exempt → 0, else product rate, else company
/// default). A client rate of 0 means "this line carries no VAT"; a positive
/// rate that is not the server's is a mismatch.
Future<Response?> enforceServerQuotationTotals(
  AppDatabase db,
  Map<String, dynamic> data,
  ServerLineResolver resolve,
) async {
  final rawLines = _lineMaps(data['items']);
  if (data['items'] == null) {
    // Header-only edit: a header money figure cannot be checked against lines
    // that were not sent, so it is not accepted at all.
    for (final k in const ['subtotal', 'tax', 'total']) {
      data.remove(k);
    }
    return null;
  }
  final ids = <int>[];
  for (final m in rawLines) {
    final id = await resolve(m);
    if (id == null) return null; // the handler raises its own FK error
    ids.add(id);
  }
  final products = await db.getProductsByIds(ids);
  final exempt = await db.getTaxExemptProductIds(ids);
  final companyDefault = await serverDefaultTaxPercent(db);

  final mismatch = <String>[];
  final calcLines = <({int productId, Map<String, dynamic> data})>[];
  final serverRates = <double>[];
  for (var i = 0; i < rawLines.length; i++) {
    final m = rawLines[i];
    final serverRate = effectiveItemTaxRate(
      rate: products[ids[i]]?.taxRate ?? 0.0,
      exempt: exempt.contains(ids[i]),
      companyDefault: companyDefault,
    );
    final supplied = finiteAmount(m['taxRate']);
    if (m.containsKey('taxRate') && supplied == null) {
      mismatch.add('items[$i].taxRate');
    } else if (supplied != null &&
        supplied > 0 &&
        (supplied - serverRate).abs() > 0.0001) {
      mismatch.add('items[$i].taxRate');
    }
    final rate = supplied != null && supplied <= 0 ? 0.0 : serverRate;
    serverRates.add(rate);
    calcLines.add((
      productId: ids[i],
      data: {...m, 'taxRate': rate},
    ));
  }
  final math = await computeServerInvoiceMath(
    db,
    calcLines,
    finiteAmount(data['discount']),
  );
  final totals = math.totals;
  for (var i = 0; i < rawLines.length; i++) {
    final m = rawLines[i];
    final tax = totals.lineTaxes[i];
    final lineTotal = FinancialUtils.round(totals.lineNets[i] + tax);
    if (m.containsKey('taxAmount') && suppliedAmountDiffers(m['taxAmount'], tax)) {
      mismatch.add('items[$i].taxAmount');
    }
    if (m.containsKey('total') && suppliedAmountDiffers(m['total'], lineTotal)) {
      mismatch.add('items[$i].total');
    }
    m['taxRate'] = serverRates[i];
    m['taxAmount'] = tax;
    m['total'] = lineTotal;
  }
  final header = <String, double>{
    'subtotal': math.subtotal,
    'discount': totals.totalDiscount,
    'tax': totals.taxAmount,
    'total': totals.total,
  };
  for (final e in header.entries) {
    if (data.containsKey(e.key) && suppliedAmountDiffers(data[e.key], e.value)) {
      mismatch.add(e.key);
    }
  }
  if (mismatch.isNotEmpty) return totalsMismatchResponse(mismatch);
  data.addAll(header);
  return null;
}

/// Purchase/sales ORDER create (no tax columns on the order lines; the line
/// `total` carries VAT when the line is taxed, exactly as the desktop order
/// forms build it): mutates [data] in place. [priceKey] is `unitCost` (PO) or
/// `unitPrice` (SO). Tax applies only when the line says so (`taxEnabled`, or
/// a positive `taxAmount`); the rate is the product's own. A PURCHASE order
/// uses the purchase invoice's rate (exempt → 0, else product, else company
/// default) and gets the server's `taxRate`/`taxAmount` to store.
Future<Response?> enforceServerOrderTotals(
  AppDatabase db,
  Map<String, dynamic> data,
  ServerLineResolver resolve, {
  required String priceKey,
}) async {
  final rawLines = _lineMaps(data['items']);
  final ids = <int>[];
  for (final m in rawLines) {
    final id = await resolve(m);
    if (id == null) return null; // the handler raises its own FK error
    ids.add(id);
  }
  final products = await db.getProductsByIds(ids);
  final purchase = priceKey == 'unitCost';
  final exempt = purchase ? await db.getTaxExemptProductIds(ids) : <int>{};
  final companyDefault = purchase ? await serverDefaultTaxPercent(db) : 0.0;
  final mismatch = <String>[];
  var sum = 0.0;
  for (var i = 0; i < rawLines.length; i++) {
    final m = rawLines[i];
    final qty = finiteAmount(m['quantity']) ?? 0.0;
    final price = finiteAmount(m[priceKey]) ?? 0.0;
    if (price < 0 || qty < 0) mismatch.add('items[$i].$priceKey');
    final net = FinancialUtils.round(qty * price);
    final suppliedTax = finiteAmount(m['taxAmount']);
    final taxed = m['taxEnabled'] is bool
        ? m['taxEnabled'] as bool
        : (suppliedTax ?? 0) > kServerTotalsTolerance;
    final rate = effectiveItemTaxRate(
      rate: products[ids[i]]?.taxRate ?? 0.0,
      exempt: exempt.contains(ids[i]),
      companyDefault: companyDefault,
    );
    final tax = taxed ? FinancialUtils.calculateTaxAmount(net, rate) : 0.0;
    final lineTotal = FinancialUtils.round(net + tax);
    if (m.containsKey('total') && suppliedAmountDiffers(m['total'], lineTotal)) {
      mismatch.add('items[$i].total');
    }
    if (purchase) {
      m['taxRate'] = taxed ? rate : 0.0;
      m['taxAmount'] = tax;
    }
    m['total'] = lineTotal;
    sum += lineTotal;
  }
  final header = FinancialUtils.round(sum);
  for (final k in const ['subtotal', 'total']) {
    if (data.containsKey(k) && suppliedAmountDiffers(data[k], header)) {
      mismatch.add(k);
    }
  }
  if (mismatch.isNotEmpty) return totalsMismatchResponse(mismatch);
  data['subtotal'] = header;
  data['total'] = header;
  return null;
}
