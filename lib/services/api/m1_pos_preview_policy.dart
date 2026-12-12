// Policy gate of the M1 phone POS preview (`dryRun`, S-TAX-2 · ت-1).
//
// The preview used to run the price/discount guard only, so a stale tax rate on
// a basket line surfaced as a refusal AFTER the cashier pressed pay. The same
// sale-line tax guard that `POST /api/sales` runs is now applied here, so the
// 403 `tax_override_not_allowed` (with `lines[].expectedRates`) reaches the
// phone before the payment dialog and it can reprice and preview again.
import 'package:shelf/shelf.dart';

import '../../data/database/database.dart';
import 'server_price_discount_guard.dart';
import 'server_sale_tax_guard.dart';

/// `null` to proceed, else the first refusal (price/discount, then tax).
/// [discountTotal] is the invoice discount plus the line discounts, exactly as
/// the sale create path replays it.
Future<Response?> enforceM1PreviewPolicy(
  Request request,
  AppDatabase db,
  Map<String, dynamic> sale,
  double discountTotal,
  List<SalesInvoiceItemsCompanion> items,
) async {
  final data = {...sale, 'discount': discountTotal};
  return await enforceSalePriceDiscountPolicy(request, db, data, items) ??
      await enforceSaleTaxPolicy(request, db, data, items);
}
