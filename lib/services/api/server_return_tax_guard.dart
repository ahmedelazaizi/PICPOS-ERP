// Return-line tax guard for the LAN host (S-TAX-2 · ت-2): POST /api/sales/return,
// the return legs of POST /api/sales/exchange and the M1 phone return that
// delegates to the former.
//
// The host used to take the line `taxRate` / `taxAmount` of a return from the
// client, so a direct host call could refund a different VAT than the invoice
// collected. The rule (decision ق-2, owner reply ت-2):
//   * a return against an invoice the host holds carries the ORIGINAL line's
//     rate, and a tax amount proportional to the returned quantity;
//   * the original line is found by product and unit price (the desktop and
//     phone payloads carry no line id); a product that sits on the invoice with
//     two different rates and cannot be told apart by price is AMBIGUOUS and is
//     refused (the answer lists every candidate rate);
//   * a return with no invoice (or one the host does not hold) is judged like a
//     sale: the product's effective rate (`expectedSaleLineRate`).
// A differing line is refused with 403 `tax_override_not_allowed` (or
// `approval_required` for a conditional grant) carrying `lines[]` with
// `expectedRates`; only the holder of `pos_tax_toggle` granted unconditionally
// passes (same verdict function as the sale guard). No new permission code.
import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import 'api_user_context.dart';
import 'server_sale_tax_guard.dart';

/// Currency tolerance of the proportional tax amount.
const double kReturnTaxAmountTolerance = 0.01;

double _factor(double qib) => qib > 0 ? qib : 1.0;

bool _sameRate(double a, double b) =>
    (a - b).abs() <= kSaleTaxRateTolerance;

/// `null` to proceed, else the refusal. [original] is the invoice the host
/// resolved (null = none named / not held).
Future<Response?> enforceReturnTaxPolicy(
  Request request,
  AppDatabase db,
  Map<String, dynamic> data,
  List<SalesInvoiceItemsCompanion> items, {
  required SalesInvoiceData? original,
}) async {
  final userId = ApiUserCtx.userIdOf(request);
  if (userId == null) return null; // requirePermission already refused.
  if (original == null) {
    return enforceSaleTaxPolicy(request, db, {...data, 'saleType': 'default'}, items);
  }

  final sold = await (db.select(db.salesInvoiceItems)
        ..where((i) => i.invoiceId.equals(original.id) & i.deletedAt.isNull()))
      .get();
  final byProduct = <int, List<SalesInvoiceItem>>{};
  for (final s in sold) {
    (byProduct[s.productId] ??= []).add(s);
  }

  final differing = <Map<String, dynamic>>[];
  for (var i = 0; i < items.length; i++) {
    final pid = items[i].productId.value;
    final candidates = byProduct[pid];
    if (candidates == null || candidates.isEmpty) continue; // not on invoice
    final rawRate = items[i].taxRate.present ? items[i].taxRate.value : 0.0;
    final sentRate = rawRate.isFinite ? rawRate : 0.0;
    final rawTax = items[i].taxAmount.present ? items[i].taxAmount.value : 0.0;
    final sentTax = rawTax.isFinite ? rawTax : 0.0;
    final retFactor = _factor(
      items[i].quantityInBase.present ? items[i].quantityInBase.value : 1.0,
    );
    final retQty = items[i].quantity.present ? items[i].quantity.value : 0.0;
    final retUnitPrice =
        items[i].unitPrice.present ? items[i].unitPrice.value : 0.0;
    final retBasePrice = retUnitPrice / retFactor;

    var pool = candidates;
    if (_distinctRates(pool).length > 1) {
      final byPrice = [
        for (final s in pool)
          if ((s.unitPrice / _factor(s.quantityInBase) - retBasePrice).abs() <=
              kReturnTaxAmountTolerance)
            s,
      ];
      if (byPrice.isNotEmpty) pool = byPrice;
    }
    final rates = _distinctRates(pool);
    Map<String, dynamic> line(String reason, {double? expectedAmount}) => {
          'line': i + 1,
          'productId': pid,
          'sentRate': sentRate,
          'expectedRates': rates,
          'reason': reason,
          'sentTaxAmount': sentTax,
          'expectedTaxAmount': ?expectedAmount,
        };
    if (rates.length > 1) {
      differing.add(line(kTaxReasonAmbiguousOriginal));
      continue;
    }
    if (!_sameRate(sentRate, rates.first)) {
      differing.add(line(taxDifferenceReason(sentRate, rates.first)));
      continue;
    }
    // Proportional tax: per base unit of the original line × returned base qty.
    final expectedAmounts = [
      for (final s in pool)
        s.quantity * _factor(s.quantityInBase) <= 0
            ? 0.0
            : s.taxAmount / (s.quantity * _factor(s.quantityInBase)) *
                retQty *
                retFactor,
    ];
    final ok = expectedAmounts.any(
      (e) => (e - sentTax).abs() <= kReturnTaxAmountTolerance,
    );
    if (!ok) {
      differing.add(line(kTaxReasonAmountDiffers,
          expectedAmount: expectedAmounts.first));
    }
  }
  if (differing.isEmpty) return null;
  return denyDifferingLineTax(request, db, userId, data, differing,
      subject: 'بند المرتجع');
}

List<double> _distinctRates(List<SalesInvoiceItem> lines) {
  final out = <double>[];
  for (final l in lines) {
    if (!out.any((r) => _sameRate(r, l.taxRate))) out.add(l.taxRate);
  }
  return out;
}
