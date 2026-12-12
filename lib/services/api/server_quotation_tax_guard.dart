// Quotation-line tax guard (S-TAX-2 · ت-2): POST/PUT /api/quotations.
//
// A quotation line states its own `taxRate`. `enforceServerQuotationTotals`
// rejects a POSITIVE rate that is not the server's, but treats a stated 0 as
// «this line carries no VAT» for any item — the same hole the sale guard closed
// for sale lines. The same verdict function ([denyDifferingLineTax]) now judges
// a zero rate on an item whose effective rate is positive: it needs
// `pos_tax_toggle` granted unconditionally (a conditional grant needs a signed
// approval proof). Sales/purchase ORDERS state no rate (the line total carries
// the product's own VAT by the server's rule), so they have nothing to guard.
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import 'api_user_context.dart';
import 'server_document_totals.dart';
import 'server_sale_tax_guard.dart';
import 'server_totals_guard.dart';

/// `null` to proceed, else the 403 answer carrying `lines[].expectedRates`.
Future<Response?> enforceQuotationTaxPolicy(
  Request request,
  AppDatabase db,
  Map<String, dynamic> data,
  ServerLineResolver resolve,
) async {
  final userId = ApiUserCtx.userIdOf(request);
  final raw = data['items'];
  if (userId == null || raw is! List) return null;

  final ids = <int>[];
  final lines = <Map<String, dynamic>>[];
  for (final r in raw) {
    if (r is! Map<String, dynamic>) return null;
    final id = await resolve(r);
    if (id == null) return null; // the handler raises its own FK error
    ids.add(id);
    lines.add(r);
  }
  final products = await db.getProductsByIds(ids);
  final exempt = await db.getTaxExemptProductIds(ids);
  final companyDefault = await serverDefaultTaxPercent(db);

  final differing = <Map<String, dynamic>>[];
  for (var i = 0; i < lines.length; i++) {
    final sent = finiteAmount(lines[i]['taxRate']);
    if (sent == null) continue; // absent: the server fills it in
    final expected = expectedSaleLineRate(
      productRate: products[ids[i]]?.taxRate ?? 0.0,
      exempt: exempt.contains(ids[i]),
      companyDefault: companyDefault,
    );
    if (sent > kSaleTaxRateTolerance || expected <= kSaleTaxRateTolerance) {
      continue; // a positive mismatch is `totals_mismatch`; 0 on 0 is fine
    }
    differing.add({
      'line': i + 1,
      'productId': ids[i],
      'sentRate': sent,
      'expectedRates': [expected],
      'reason': taxDifferenceReason(sent, expected),
    });
  }
  if (differing.isEmpty) return null;
  return denyDifferingLineTax(request, db, userId, data, differing,
      subject: 'بند عرض السعر');
}
